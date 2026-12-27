-- PLA-02, PLA-03 y el aguinaldo de PLA-04: planilla mensual y de aguinaldo, aprobación, asiento y deuda por pagar de cada trabajador (docs/plan-planillas.md).
-- El sistema calcula y muestra; el asiento sale solo al aprobar. Aprobar congela lo usado: cambiar un haber o un porcentaje no altera un mes aprobado.
-- El pago no está aquí: cada líquido es una deuda por pagar de Cuentas, y pagarla no repite el gasto.
-- Los sueldos los ven y registran solo Administración y Contabilidad.

-- ---------------------------------------------------------------- tablas
-- «c:CODIGO» es un concepto de la planilla; los demás rubros son fijos, y los del finiquito se usan en su migración. Las cuentas van por código: el asiento las busca en el plan de su fecha.
create table app.planilla_cuenta (
  org_id uuid not null references app.org (id),
  rubro text not null check (rubro in ('haber', 'liquido', 'aguinaldo', 'indemnizacion', 'desahucio', 'vacacion', 'finiquito_otros', 'finiquito_descuentos', 'beneficios') or rubro like 'c:%'),
  cuenta_codigo text not null check (cuenta_codigo ~ '^[0-9]{1,7}$'),
  fondo text,
  primary key (org_id, rubro)
);
create table app.planilla (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  clase text not null default 'mensual' check (clase in ('mensual', 'aguinaldo')),
  mes date not null check (mes = date_trunc('month', mes)::date and (clase = 'mensual' or extract(month from mes) = 12)), -- la del aguinaldo va en diciembre de su año
  estado text not null default 'borrador' check (estado in ('borrador', 'aprobada', 'anulada')),
  fecha date, -- la del asiento
  total numeric(18, 2), -- líquido pagable de todos
  asiento_id uuid,
  aprobada_por uuid references auth.users (id),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  anulacion_id uuid,
  anulada_motivo text check (char_length(btrim(anulada_motivo)) between 1 and 200),
  constraint planilla_estado_datos check (
    (asiento_id is null) = (fecha is null) and (asiento_id is null) = (total is null) and (asiento_id is null) = (aprobada_por is null)
    and (estado <> 'borrador' or asiento_id is null) and (estado <> 'aprobada' or asiento_id is not null)
    and (estado = 'anulada') = (anulada_motivo is not null) and (anulacion_id is not null) = (estado = 'anulada' and asiento_id is not null)),
  unique (org_id, id),
  unique (org_id, asiento_id),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id),
  foreign key (org_id, anulacion_id) references app.asiento (org_id, id)
);
create unique index planilla_mes on app.planilla (org_id, clase, mes) where estado <> 'anulada';
create table app.planilla_linea (
  org_id uuid not null,
  planilla_id uuid not null,
  trabajador_id uuid not null,
  dias int check (dias between 0 and 360), -- vacío: los que salen de la fecha de ingreso o retiro. En el aguinaldo, los del año
  novedades jsonb not null default '[]' check (jsonb_typeof(novedades) = 'array'), -- [{concepto, importe, obligacion_id?}]
  promedio numeric(18, 2) check (promedio > 0), -- solo aguinaldo: el que escribe la contadora cuando no hay tres planillas
  promedio_motivo text check (char_length(btrim(promedio_motivo)) between 1 and 200),
  resultado jsonb, -- lo aprobado, congelado
  obligacion_id uuid, -- la deuda por el líquido
  primary key (planilla_id, trabajador_id),
  check ((promedio is null) = (promedio_motivo is null)),
  foreign key (org_id, planilla_id) references app.planilla (org_id, id),
  foreign key (org_id, trabajador_id) references app.trabajador (org_id, id),
  foreign key (org_id, obligacion_id) references app.obligacion (org_id, id)
);
create unique index planilla_linea_deuda on app.planilla_linea (org_id, obligacion_id) where obligacion_id is not null;

-- El finiquito de quien se retira (sus funciones van en la migración siguiente). El aguinaldo mira esta tabla para no pagar dos veces.
create table app.finiquito (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references app.org (id),
  trabajador_id uuid not null,
  estado text not null default 'borrador' check (estado in ('borrador', 'aprobado', 'anulado')),
  datos jsonb not null default '{}' check (jsonb_typeof(datos) = 'object'), -- lo que escribe la contadora
  resultado jsonb, -- lo aprobado, congelado
  fecha date, -- la del asiento
  total numeric(18, 2),
  asiento_id uuid,
  obligacion_id uuid, -- la deuda por el líquido
  aprobado_por uuid references auth.users (id),
  creado_por uuid default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  anulacion_id uuid,
  anulado_motivo text check (char_length(btrim(anulado_motivo)) between 1 and 200),
  constraint finiquito_estado_datos check (
    (asiento_id is null) = (fecha is null) and (asiento_id is null) = (total is null) and (asiento_id is null) = (aprobado_por is null) and (asiento_id is null) = (resultado is null)
    and (estado <> 'borrador' or asiento_id is null) and (estado <> 'aprobado' or asiento_id is not null)
    and (estado = 'anulado') = (anulado_motivo is not null) and (anulacion_id is not null) = (estado = 'anulado' and asiento_id is not null)),
  unique (org_id, id),
  unique (org_id, asiento_id),
  unique (org_id, obligacion_id),
  foreign key (org_id, trabajador_id) references app.trabajador (org_id, id),
  foreign key (org_id, asiento_id) references app.asiento (org_id, id),
  foreign key (org_id, anulacion_id) references app.asiento (org_id, id),
  foreign key (org_id, obligacion_id) references app.obligacion (org_id, id)
);
create unique index finiquito_trabajador on app.finiquito (org_id, trabajador_id) where estado <> 'anulado';
alter table app.finiquito enable row level security;
revoke all on app.finiquito from public, anon, authenticated;
create trigger no_borrar before delete on app.finiquito for each row execute function app.no_borrar();
select app.auditar_tabla('app.finiquito');
comment on table app.finiquito is 'bitacora:{"modulo":"Contabilidad","nombre":"finiquito","registro":["trabajador_id"]}';

-- Lo que va bajo el nombre del sindicato en la boleta: fundación, resolución, dirección.
alter table app.org add column boleta_encabezado text check (char_length(boleta_encabezado) between 1 and 300);

alter table app.planilla_cuenta enable row level security;
alter table app.planilla enable row level security;
alter table app.planilla_linea enable row level security;
revoke all on app.planilla_cuenta, app.planilla, app.planilla_linea from public, anon, authenticated;
create trigger no_borrar before delete on app.planilla_cuenta for each row execute function app.no_borrar();
create trigger no_borrar before delete on app.planilla for each row execute function app.no_borrar();
create trigger no_borrar before delete on app.planilla_linea for each row execute function app.no_borrar();
select app.auditar_tabla('app.planilla_cuenta');
select app.auditar_tabla('app.planilla');
select app.auditar_tabla('app.planilla_linea');
comment on table app.planilla_cuenta is 'bitacora:{"modulo":"Contabilidad","nombre":"cuenta de la planilla","registro":["rubro"]}';
comment on table app.planilla is 'bitacora:{"modulo":"Contabilidad","nombre":"planilla de sueldos","registro":["mes"]}';
comment on table app.planilla_linea is 'bitacora:{"modulo":"Contabilidad","nombre":"trabajador en la planilla","registro":["trabajador_id"]}';

-- ---------------------------------------------------------------- ayudas
create function app.planilla_mes(p_mes date) returns text language sql immutable set search_path = '' as $$
  select (array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'])[extract(month from p_mes)::int]
         || ' de ' || extract(year from p_mes)
$$;

-- Días de un mes de 30: quien trabajó el mes completo tiene 30, tenga el mes 28 o 31.
create function app.planilla_dias(p_mes date, p_ingreso date, p_retiro date) returns int language sql immutable set search_path = '' as $$
  select greatest(0, case when p_retiro < f.fin then least(extract(day from p_retiro)::int, 30) else 30 end
                     - case when p_ingreso > p_mes then least(extract(day from p_ingreso)::int, 30) else 1 end + 1)
  from (select (p_mes + interval '1 month - 1 day')::date as fin) f
$$;

-- Los tramos de un mes por haber: qué días de ese mes de 30 van con cada contrato. Sus días suman los de planilla_dias.
create function app.planilla_tramos(p_org uuid, p_trabajador uuid, p_mes date, p_ingreso date, p_retiro date) returns jsonb language sql stable set search_path = '' as $$
  with m as (select greatest(p_mes, p_ingreso) as desde, (p_mes + interval '1 month - 1 day')::date as fin),
  c as (select greatest(k.desde, m.desde) as desde, k.haber_basico, m.fin from app.trabajador_contrato k, m
        where k.org_id = p_org and k.trabajador_id = p_trabajador and k.desde <= least(m.fin, p_retiro)
          and k.desde >= coalesce((app.trabajador_contrato_al(p_org, p_trabajador, m.desde)).desde, m.desde)),
  d as (select c.desde, c.haber_basico,
               coalesce(lead(least(extract(day from c.desde)::int, 30)) over (order by c.desde) - 1,
                        case when p_retiro < c.fin then least(extract(day from p_retiro)::int, 30) else 30 end)
               - least(extract(day from c.desde)::int, 30) + 1 as dias
        from c)
  select coalesce(jsonb_agg(jsonb_build_object('desde', d.desde, 'haber_basico', d.haber_basico, 'dias', d.dias) order by d.desde), '[]') from d where d.dias > 0
$$;

-- Lo que la persona debe en bolivianos y se le puede descontar.
create function app.planilla_deudas(p_org uuid, p_persona uuid) returns jsonb language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'codigo', d.codigo, 'descripcion', d.descripcion, 'saldo', r.saldo) order by d.codigo), '[]')
  from app.obligacion d cross join lateral app.obligacion_resumen(p_org, array[d.id]) r
  where d.org_id = p_org and d.persona_id = p_persona and d.tipo = 'cobrar' and d.moneda = 'BOB' and r.saldo > 0 and not r.anulada
    and not exists (select 1 from app.deuda_hojas h where h.org_id = p_org and h.obligacion_id = d.id)
$$;

-- Quiénes trabajaron el periodo de una planilla y no están en ella (se registraron o se les corrigió la fecha después de aprobarla).
create function app.planilla_faltan(p_org uuid, p_planilla uuid) returns text language sql stable set search_path = '' as $$
  select string_agg(p.nombre, ', ' order by p.nombre)
  from app.planilla q join app.trabajador t on t.org_id = q.org_id join app.persona p on p.org_id = t.org_id and p.id = t.persona_id
  where q.org_id = p_org and q.id = p_planilla and t.fecha_ingreso <= (q.mes + interval '1 month - 1 day')::date
    and (t.fecha_retiro is null or case q.clase when 'mensual' then t.fecha_retiro >= q.mes else t.fecha_retiro > (q.mes + interval '1 month - 1 day')::date end)
    and not exists (select 1 from app.planilla_linea l where l.org_id = p_org and l.planilla_id = p_planilla and l.trabajador_id = t.id and l.resultado is not null)
$$;

-- Huella del cálculo que se ve: al aprobar tiene que ser el mismo, fila por fila y no solo el total.
create function app.planilla_huella(p_lineas jsonb) returns text language sql immutable set search_path = '' as $$
  select md5(coalesce(jsonb_agg(jsonb_build_array(x -> 'trabajador_id', x -> 'resultado') order by x ->> 'trabajador_id'), '[]')::text) from jsonb_array_elements(p_lineas) x
$$;

-- Días entre dos fechas con meses de 30 y años de 360, las dos incluidas: enero a diciembre son 360.
create function app.dias_360(p_desde date, p_hasta date) returns int language sql immutable set search_path = '' as $$
  select greatest(0, (extract(year from p_hasta)::int - extract(year from p_desde)::int) * 360 + (extract(month from p_hasta)::int - extract(month from p_desde)::int) * 30
    + case when p_hasta = (date_trunc('month', p_hasta) + interval '1 month - 1 day')::date then 30 else extract(day from p_hasta)::int end - least(extract(day from p_desde)::int, 30) + 1)
$$;

-- El promedio de lo ganado en los tres últimos meses completos aprobados, de los seis anteriores a la fecha. Con menos de tres no hay promedio: lo escribe la contadora.
create function app.planilla_promedio(p_org uuid, p_trabajador uuid, p_antes date) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('meses', coalesce(jsonb_agg(jsonb_build_object('mes', m.mes, 'haber', m.haber, 'otros', m.ganado - m.haber, 'ganado', m.ganado) order by m.mes), '[]'),
                            'promedio', case when count(*) = 3 then round(sum(m.ganado) / 3, 2) end,
                            'aviso', case when count(*) = 3 and max(m.mes) < (p_antes - interval '1 month')::date
                                          then 'El promedio no usa ' || app.planilla_mes((p_antes - interval '1 month')::date) || ': falta aprobar esa planilla o no trabajó el mes completo.' end)
  from (select p.mes, (l.resultado ->> 'haber')::numeric as haber, (l.resultado ->> 'ganado')::numeric as ganado
        from app.planilla_linea l join app.planilla p on p.org_id = l.org_id and p.id = l.planilla_id
        where l.org_id = p_org and l.trabajador_id = p_trabajador and p.clase = 'mensual' and p.estado = 'aprobada' and p.mes < p_antes and p.mes >= p_antes - interval '6 months'
          and (l.resultado ->> 'dias')::int = 30
        order by p.mes desc limit 3) m
$$;

-- El aguinaldo: promedio ÷ 360 × días del año. Entra quien sigue trabajando después del 31 de diciembre; el de quien se retira hasta ese día va en su finiquito.
create function app.aguinaldo_calculo(p_org uuid, p_planilla uuid) returns table (trabajador_id uuid, persona_id uuid, resultado jsonb, error text, aviso text)
language plpgsql stable set search_path = '' as $$
declare
  v_ini date;
  v_fin date;
  v_min numeric;
  v_t record;
  v_p jsonb;
  v_prom numeric;
  v_dias int;
  v_imp numeric;
begin
  select date_trunc('year', p.mes)::date, (p.mes + interval '1 month - 1 day')::date into v_ini, v_fin from app.planilla p where p.org_id = p_org and p.id = p_planilla;
  v_min := app.parametro_laboral_al(p_org, 'AGUINALDO_DIAS', v_fin);
  for v_t in
    select t.id, t.persona_id as persona, t.fecha_ingreso, p.nombre, p.documento, l.dias, l.promedio, l.promedio_motivo
    from app.trabajador t join app.persona p on p.org_id = t.org_id and p.id = t.persona_id
    left join app.planilla_linea l on l.org_id = t.org_id and l.planilla_id = p_planilla and l.trabajador_id = t.id
    where t.org_id = p_org and t.fecha_ingreso <= v_fin and (t.fecha_retiro is null or t.fecha_retiro > v_fin)
    order by p.nombre, t.fecha_ingreso
  loop
    trabajador_id := v_t.id;
    persona_id := v_t.persona;
    error := null;
    aviso := null;
    v_p := app.planilla_promedio(p_org, v_t.id, date_trunc('month', v_fin)::date);
    v_prom := coalesce(v_t.promedio, (v_p ->> 'promedio')::numeric);
    v_dias := coalesce(v_t.dias, app.dias_360(greatest(v_ini, v_t.fecha_ingreso), v_fin));
    v_imp := 0;
    if v_min is null then
      error := 'Falta el parámetro AGUINALDO_DIAS: cuántos días hay que haber trabajado para tener aguinaldo.';
    elsif v_dias < v_min then
      aviso := format('Trabajó %s días del año: el mínimo es %s y no le corresponde.', v_dias, trim_scale(v_min));
    elsif exists (select 1 from app.finiquito f where f.org_id = p_org and f.trabajador_id = v_t.id and f.estado = 'aprobado' and (f.resultado ->> 'aguinaldo')::numeric > 0
                    and date_trunc('year', (f.resultado ->> 'retiro')::date) = v_ini) then
      aviso := 'Su aguinaldo de este año ya está en su finiquito.';
    elsif v_prom is null then
      error := 'No hay tres meses completos aprobados antes de diciembre: escribe el promedio y de dónde sale.';
    else
      v_imp := round(v_prom * v_dias / 360, 2);
      aviso := nullif(concat_ws(' ', case when v_t.promedio is null then v_p ->> 'aviso' end,
        case when v_t.dias > app.dias_360(greatest(v_ini, v_t.fecha_ingreso), v_fin) then 'Los días escritos son más que los de su fecha de ingreso.' end), '');
    end if;
    resultado := jsonb_build_object('nombre', v_t.nombre, 'documento', v_t.documento, 'cargo', (app.trabajador_contrato_al(p_org, v_t.id, v_fin)).cargo, 'ingreso', v_t.fecha_ingreso, 'retiro', null,
      'haber_basico', v_prom, 'dias', v_dias, 'haber', v_imp, 'conceptos', '[]'::jsonb, 'ganado', v_imp, 'descuentos', 0, 'liquido', v_imp,
      'meses', case when v_t.promedio is null then v_p -> 'meses' end, 'promedio_motivo', v_t.promedio_motivo);
    return next;
  end loop;
end $$;

-- El primer descuento que no se va a poder aplicar, para verlo en la fila y no recién al aprobar: su deuda no alcanza o es posterior al asiento.
create function app.planilla_sin_saldo(p_org uuid, p_items jsonb, p_fecha date) returns text language sql stable set search_path = '' as $$
  select min(case when s.anulada or s.saldo < (x ->> 'importe')::numeric
                  then format('La deuda %s solo tiene Bs %s por descontar.', d.codigo, to_char(case when s.anulada then 0 else s.saldo end, 'FM999999990.00'))
                  else format('La deuda %s es posterior al %s, la fecha del asiento.', d.codigo, to_char(p_fecha, 'DD/MM/YYYY')) end)
  from jsonb_array_elements(p_items) x join app.obligacion d on d.org_id = p_org and d.id = (x ->> 'obligacion_id')::uuid
  cross join lateral app.obligacion_resumen(p_org, array[d.id]) s
  where s.anulada or s.saldo < (x ->> 'importe')::numeric or d.fecha > p_fecha
$$;

-- El cálculo de una planilla sin aprobar: una fila por quien trabajó algún día del mes.
create function app.planilla_calculo(p_org uuid, p_planilla uuid) returns table (trabajador_id uuid, persona_id uuid, resultado jsonb, error text, aviso text)
language plpgsql stable set search_path = '' as $$
declare
  v_mes date;
  v_fin date;
  v_smn numeric;
  v_t record;
  v_c record;
  v_k app.trabajador_contrato;
  v_desde date;
  v_tramos jsonb;
  v_habers int;
  v_menor numeric;
  v_dias int;
  v_haber numeric;
  v_ing numeric;
  v_des numeric;
  v_imp numeric;
  v_pct numeric;
  v_items jsonb;
  v_clase text;
begin
  select p.mes into v_mes from app.planilla p where p.org_id = p_org and p.id = p_planilla and p.clase = 'mensual';
  if not found then
    return query select * from app.aguinaldo_calculo(p_org, p_planilla);
    return;
  end if;
  v_fin := (v_mes + interval '1 month - 1 day')::date;
  v_smn := app.parametro_laboral_al(p_org, 'SMN', v_fin);
  for v_t in
    select t.id, t.persona_id as persona, t.fecha_ingreso, t.fecha_retiro, p.nombre, p.documento, l.dias, coalesce(l.novedades, '[]') as novedades
    from app.trabajador t join app.persona p on p.org_id = t.org_id and p.id = t.persona_id
    left join app.planilla_linea l on l.org_id = t.org_id and l.planilla_id = p_planilla and l.trabajador_id = t.id
    where t.org_id = p_org and t.fecha_ingreso <= v_fin and (t.fecha_retiro is null or t.fecha_retiro >= v_mes)
    order by p.nombre, t.fecha_ingreso
  loop
    trabajador_id := v_t.id;
    persona_id := v_t.persona;
    error := null;
    aviso := null;
    v_desde := greatest(v_mes, v_t.fecha_ingreso);
    v_k := app.trabajador_contrato_al(p_org, v_t.id, least(v_fin, coalesce(v_t.fecha_retiro, v_fin)));
    v_dias := coalesce(v_t.dias, app.planilla_dias(v_mes, v_t.fecha_ingreso, v_t.fecha_retiro));
    -- Si el haber cambió dentro del mes, cada tramo se paga con el suyo y se redondea una sola vez.
    v_tramos := app.planilla_tramos(p_org, v_t.id, v_mes, v_t.fecha_ingreso, v_t.fecha_retiro);
    select coalesce(round(sum((x ->> 'haber_basico')::numeric * (x ->> 'dias')::int) / 30, 2), 0), count(distinct (x ->> 'haber_basico')::numeric), min((x ->> 'haber_basico')::numeric)
    into v_haber, v_habers, v_menor from jsonb_array_elements(v_tramos) x;
    if v_t.dias is not null then
      v_haber := round(coalesce(v_k.haber_basico, 0) * v_dias / 30, 2);
    end if;
    if v_k.haber_basico is null then
      error := 'Falta su haber básico.';
    elsif (app.trabajador_contrato_al(p_org, v_t.id, v_desde)).desde is null then
      error := format('Falta su haber básico desde el %s.', to_char(v_desde, 'DD/MM/YYYY'));
    elsif v_habers > 1 and v_t.dias is not null then
      error := 'Su haber cambió durante el mes y los días se escribieron a mano: no se sabe con cuál pagarlos. Deja los días vacíos para que se repartan por las fechas; una falta se anota como descuento.';
    end if;
    if v_t.dias > app.planilla_dias(v_mes, v_t.fecha_ingreso, v_t.fecha_retiro) then
      aviso := concat_ws(' ', aviso, format('Se escribieron %s días y sus fechas de ingreso y retiro dan %s.', v_t.dias, app.planilla_dias(v_mes, v_t.fecha_ingreso, v_t.fecha_retiro)));
    end if;
    if coalesce(v_menor, v_k.haber_basico) < v_smn then
      aviso := concat_ws(' ', aviso, 'Su haber es menor al salario mínimo.');
    end if;

    v_items := '[]';
    v_ing := v_haber;
    v_des := 0;
    foreach v_clase in array array['ingreso', 'descuento'] loop -- primero lo que suma: los descuentos en porcentaje van sobre el total ganado
      for v_c in
        select k.codigo, k.nombre, k.modo, null::numeric as importe, null::uuid as deuda, 0 as n
        from app.planilla_concepto k where k.org_id = p_org and k.clase = v_clase and k.modo = 'porcentaje' and k.activo
        union all
        select k.codigo, k.nombre, k.modo, (x.v ->> 'importe')::numeric, (x.v ->> 'obligacion_id')::uuid, x.n::int
        from jsonb_array_elements(v_t.novedades) with ordinality x (v, n)
        join app.planilla_concepto k on k.org_id = p_org and k.codigo = x.v ->> 'concepto' and k.clase = v_clase and k.modo = 'fijo'
        order by 6, 1
      loop
        v_pct := null;
        v_imp := v_c.importe;
        if v_c.modo = 'porcentaje' then
          v_pct := app.parametro_laboral_al(p_org, v_c.codigo, v_fin);
          if v_pct is null then
            error := coalesce(error, format('Falta el porcentaje de «%s» para este mes.', v_c.nombre));
            continue;
          end if;
          v_imp := round((case v_clase when 'ingreso' then v_haber else v_ing end) * v_pct / 100, 2);
        end if;
        continue when v_imp = 0;
        v_items := v_items || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('clase', v_clase, 'codigo', v_c.codigo, 'nombre', v_c.nombre, 'porcentaje', v_pct,
          'importe', v_imp, 'obligacion_id', v_c.deuda, 'deuda', (select d.codigo from app.obligacion d where d.org_id = p_org and d.id = v_c.deuda))));
        if v_clase = 'descuento' then
          v_des := v_des + v_imp;
        end if;
      end loop;
      if v_clase = 'ingreso' then
        v_ing := v_ing + coalesce((select sum((i ->> 'importe')::numeric) from jsonb_array_elements(v_items) i), 0);
      end if;
    end loop;
    if v_des > v_ing then
      error := coalesce(error, 'Los descuentos superan lo ganado.');
    end if;
    -- El concepto pudo cambiar después de escribir la fila: no se pierde ni cambia de signo sin decirlo.
    if exists (select 1 from jsonb_array_elements(v_t.novedades) x left join app.planilla_concepto k on k.org_id = p_org and k.codigo = x ->> 'concepto' and k.modo = 'fijo'
               where k.codigo is null or x ? 'obligacion_id' and k.clase <> 'descuento') then
      error := coalesce(error, 'Cambió un concepto de sus ingresos o descuentos: revísalos y guarda otra vez.');
    end if;
    error := coalesce(error, app.planilla_sin_saldo(p_org, v_t.novedades, least(v_fin, app.hoy(p_org))));
    if exists (select 1 from jsonb_array_elements(v_t.novedades) x join app.planilla_concepto k on k.org_id = p_org and k.codigo = x ->> 'concepto' and k.clase = 'descuento'
               where not x ? 'obligacion_id') and app.planilla_deudas(p_org, v_t.persona) <> '[]' then
      aviso := concat_ws(' ', aviso, 'Hay un descuento sin deuda elegida y tiene deudas por descontar: si es de una de ellas, elígela para que baje su saldo.');
    end if;
    resultado := jsonb_build_object('nombre', v_t.nombre, 'documento', v_t.documento, 'cargo', v_k.cargo, 'ingreso', v_t.fecha_ingreso, 'retiro', v_t.fecha_retiro,
      'haber_basico', v_k.haber_basico, 'dias', v_dias, 'haber', v_haber, 'conceptos', v_items, 'ganado', v_ing, 'descuentos', v_des, 'liquido', v_ing - v_des)
      || case when v_habers > 1 and v_t.dias is null then jsonb_build_object('tramos', v_tramos) else '{}'::jsonb end;
    return next;
  end loop;
end $$;

-- Lo que falta configurar para aprobar: rubros usados sin cuenta. Un descuento que baja una deuda usa la cuenta de esa deuda.
create function app.planilla_sin_cuenta(p_org uuid, p_clase text, p_lineas jsonb) returns text language sql stable set search_path = '' as $$
  select string_agg(u.nombre, ', ' order by u.nombre) from (
    select case p_clase when 'mensual' then 'haber' else 'aguinaldo' end as rubro, case p_clase when 'mensual' then 'sueldos' else 'aguinaldos' end as nombre
    union select case p_clase when 'mensual' then 'liquido' else 'beneficios' end, case p_clase when 'mensual' then 'sueldos por pagar' else 'beneficios por pagar' end
    union select 'c:' || (i ->> 'codigo'), i ->> 'nombre' from jsonb_array_elements(p_lineas) l, jsonb_array_elements(l -> 'resultado' -> 'conceptos') i where not i ? 'obligacion_id') u
  where not exists (select 1 from app.planilla_cuenta c where c.org_id = p_org and c.rubro = u.rubro)
$$;

-- Qué clase de cuenta lleva cada rubro fijo.
create function app.planilla_rubro(p_rubro text) returns text language sql immutable set search_path = '' as $$
  select case when p_rubro in ('liquido', 'beneficios') then 'liquido' when p_rubro = 'finiquito_descuentos' then 'descuento'
              when p_rubro in ('haber', 'aguinaldo', 'indemnizacion', 'desahucio', 'vacacion', 'finiquito_otros') then 'haber' end
$$;

-- La línea del asiento que baja una deuda del trabajador. La deuda ya está bloqueada por quien llama.
create function app.planilla_descuento(p_org uuid, p_persona uuid, p_obligacion uuid, p_importe numeric, p_fecha date, p_nombre text) returns jsonb language plpgsql set search_path = '' as $$
declare
  v_d app.obligacion;
  v_r record;
begin
  select * into v_d from app.obligacion d where d.org_id = p_org and d.id = p_obligacion;
  select * into v_r from app.obligacion_resumen(p_org, array[v_d.id]);
  if v_d.persona_id <> p_persona or v_r.anulada or v_r.saldo < p_importe then
    raise exception '%: la deuda % solo tiene Bs % por descontar.', p_nombre, v_d.codigo, case when v_r.anulada then 0 else v_r.saldo end using errcode = 'P0001';
  end if;
  if v_d.fecha > p_fecha then
    raise exception '%: la deuda % es posterior al %, la fecha del asiento.', p_nombre, v_d.codigo, to_char(p_fecha, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  return jsonb_build_object('cuenta', v_d.cuenta_codigo, 'haber', p_importe, 'persona_id', p_persona, 'obligacion_id', v_d.id, 'glosa', v_d.codigo);
end $$;

-- Crea la deuda por pagar y devuelve su línea del asiento.
create function app.planilla_deuda(p_org uuid, p_persona uuid, p_cuenta text, p_importe numeric, p_fecha date, p_que text) returns jsonb language plpgsql set search_path = '' as $$
declare
  v_id uuid;
  v_cod text;
begin
  insert into app.obligacion (org_id, tipo, serie, numero, persona_id, cuenta_codigo, moneda, importe, fecha, descripcion)
  values (p_org, 'pagar', app.obl_serie(p_org, 'pagar'), app.siguiente_numero('CXP'), p_persona, p_cuenta, 'BOB', p_importe, p_fecha, p_que)
  returning id, codigo into v_id, v_cod;
  insert into app.obligacion_cuota (org_id, obligacion_id, n, vencimiento, importe) values (p_org, v_id, 1, null, p_importe);
  return jsonb_build_object('cuenta', p_cuenta, 'haber', p_importe, 'persona_id', p_persona, 'obligacion_id', v_id, 'glosa', v_cod);
end $$;

-- Antes de anular: ninguna de estas deudas por pagar tiene pagos.
create function app.planilla_sin_pagos(p_org uuid, p_deudas uuid[]) returns void language plpgsql set search_path = '' as $$
declare
  v_txt text;
begin
  select string_agg(d.codigo, ', ' order by d.codigo) into v_txt
  from app.obligacion d cross join lateral app.obligacion_saldo(p_org, d.id) s where d.org_id = p_org and d.id = any (p_deudas) and s.bs <> d.importe;
  if v_txt is not null then
    raise exception 'Ya hay pagos (%): anúlalos primero en Cuentas.', v_txt using errcode = 'P0001';
  end if;
end $$;
revoke all on function app.planilla_mes(date), app.planilla_dias(date, date, date), app.planilla_calculo(uuid, uuid),
  app.planilla_sin_cuenta(uuid, text, jsonb), app.planilla_sin_saldo(uuid, jsonb, date), app.planilla_tramos(uuid, uuid, date, date, date), app.planilla_deudas(uuid, uuid), app.planilla_faltan(uuid, uuid), app.planilla_huella(jsonb), app.dias_360(date, date), app.planilla_promedio(uuid, uuid, date), app.aguinaldo_calculo(uuid, uuid), app.planilla_rubro(text),
  app.planilla_descuento(uuid, uuid, uuid, numeric, date, text), app.planilla_deuda(uuid, uuid, text, numeric, date, text), app.planilla_sin_pagos(uuid, uuid[]) from public, anon, authenticated;

-- ---------------------------------------------------------------- configuración
create function public.planilla_cuentas() returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return jsonb_build_object('encabezado', (select o.boleta_encabezado from app.org o where o.id = v_org), 'rubros', (
    select jsonb_agg(jsonb_build_object('rubro', r.rubro, 'nombre', r.nombre, 'clase', r.clase, 'cuenta', c.cuenta_codigo, 'fondo', c.fondo) order by r.n, r.nombre)
    from (select 1 as n, 'haber' as rubro, 'Sueldos' as nombre, 'haber' as clase
          union all select 2, 'liquido', 'Sueldos por pagar', 'liquido'
          union all select 4 + f.n, f.rubro, f.nombre, app.planilla_rubro(f.rubro)
            from (values (1, 'aguinaldo', 'Aguinaldos'), (2, 'indemnizacion', 'Indemnizaciones'), (3, 'desahucio', 'Desahucios'), (4, 'vacacion', 'Vacaciones pagadas'),
                         (5, 'finiquito_otros', 'Otros pagos del finiquito'), (6, 'finiquito_descuentos', 'Otros descuentos del finiquito'), (7, 'beneficios', 'Beneficios por pagar')) f (n, rubro, nombre)
          union all select 3, 'c:' || k.codigo, k.nombre, k.clase from app.planilla_concepto k where k.org_id = v_org and k.activo) r
    left join app.planilla_cuenta c on c.org_id = v_org and c.rubro = r.rubro),
    -- Los sueldos por pagar van en una cuenta de deudas por pagar; lo demás, en una de gasto, pasivo o ingreso que no lleve saldo por persona.
    'por_pagar', (select coalesce(jsonb_agg(jsonb_build_object('codigo', k.codigo, 'nombre', k.nombre) order by k.codigo), '[]')
      from app.cuenta_deuda d join app.cuenta k on k.org_id = v_org and k.plan_id = app.plan_vigente(v_org, app.hoy(v_org)) and k.codigo = d.cuenta_codigo
      where d.org_id = v_org and d.tipo = 'pagar' and k.moneda = 'BOB' and k.activa and k.imputable),
    'otras', (select coalesce(jsonb_agg(jsonb_build_object('codigo', k.codigo, 'nombre', k.nombre, 'clase', k.clase) order by k.codigo), '[]')
      from app.cuenta k where k.org_id = v_org and k.plan_id = app.plan_vigente(v_org, app.hoy(v_org)) and k.clase in ('gasto', 'pasivo', 'ingreso')
        and k.moneda = 'BOB' and k.activa and k.imputable and not k.requiere_auxiliar and app.cuenta_reservada(v_org, k.codigo) is null));
end $$;

create function public.guardar_planilla_cuenta(p_rubro text, p_cuenta text, p_fondo text) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_clase text;
  v_cuenta app.clase_cuenta;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.planilla_candado(v_org);
  v_clase := coalesce(app.planilla_rubro(p_rubro), (select k.clase from app.planilla_concepto k where k.org_id = v_org and 'c:' || k.codigo = p_rubro));
  if v_clase is null then
    raise exception 'el concepto de la planilla no existe' using errcode = 'P0002';
  end if;
  if v_clase = 'liquido' then
    if p_fondo is not null then
      raise exception 'lo que queda por pagar no lleva fondo' using errcode = 'P0001';
    end if;
    if not exists (select 1 from app.cuenta_deuda d join app.cuenta k on k.org_id = v_org and k.plan_id = app.plan_vigente(v_org, app.hoy(v_org)) and k.codigo = d.cuenta_codigo
                   where d.org_id = v_org and d.tipo = 'pagar' and d.cuenta_codigo = p_cuenta and k.moneda = 'BOB' and k.activa and k.imputable) then
      raise exception 'lo que queda por pagar va en una cuenta marcada como deuda por pagar, en bolivianos' using errcode = 'P0001';
    end if;
  else
    perform app.obl_contrapartida(v_org, p_cuenta, p_fondo, app.hoy(v_org));
    select k.clase into v_cuenta from app.cuenta k where k.org_id = v_org and k.plan_id = app.plan_vigente(v_org, app.hoy(v_org)) and k.codigo = p_cuenta;
    if v_cuenta <> 'gasto' and v_clase in ('haber', 'ingreso') then
      raise exception 'lo que gana el trabajador va en una cuenta de gasto: la % no lo es', p_cuenta using errcode = 'P0001';
    end if;
    if v_cuenta not in ('gasto', 'pasivo', 'ingreso') then
      raise exception 'un descuento va en una cuenta de pasivo, de ingreso o de gasto: la % no lo es', p_cuenta using errcode = 'P0001';
    end if;
  end if;
  insert into app.planilla_cuenta (org_id, rubro, cuenta_codigo, fondo) values (v_org, p_rubro, p_cuenta, p_fondo)
  on conflict (org_id, rubro) do update set cuenta_codigo = excluded.cuenta_codigo, fondo = excluded.fondo;
end $$;

create function public.guardar_boleta_encabezado(p_lineas text[]) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  if cardinality(p_lineas) > 4 then
    raise exception 'El encabezado admite hasta 4 líneas.' using errcode = 'P0001';
  end if;
  update app.org o set boleta_encabezado = (select nullif(string_agg(app.obl_texto(to_jsonb(x.t), 'cada línea del encabezado', 70, false), E'\n' order by x.n), '')
                                            from unnest(p_lineas) with ordinality x (t, n)) where o.id = v_org;
end $$;

-- ---------------------------------------------------------------- borrador
create function public.abrir_planilla(p_mes date, p_clase text default 'mensual') returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.planilla_candado(v_org);
  if p_clase is null or p_clase not in ('mensual', 'aguinaldo') then
    raise exception 'la planilla es mensual o de aguinaldo' using errcode = 'P0001';
  end if;
  if p_mes is null or not isfinite(p_mes) or p_clase = 'aguinaldo' and extract(month from p_mes) <> 12 or p_mes <> date_trunc('month', p_mes)::date or p_mes > app.hoy(v_org) then
    raise exception 'Elige un mes que ya empezó.' using errcode = 'P0001';
  end if;
  if p_mes < '2027-01-01' then
    raise exception 'El sistema empieza en 2027: no se hacen planillas de meses anteriores.' using errcode = 'P0001';
  end if;
  perform app.exigir_periodo_abierto(v_org, least((p_mes + interval '1 month - 1 day')::date, app.hoy(v_org)));
  select p.id into v_id from app.planilla p where p.org_id = v_org and p.clase = p_clase and p.mes = p_mes and p.estado <> 'anulada';
  if v_id is null then
    insert into app.planilla (org_id, clase, mes) values (v_org, p_clase, p_mes) returning id into v_id;
  end if;
  return v_id;
end $$;

create function public.guardar_planilla_linea(p_planilla uuid, p_trabajador uuid, p_dias int, p_novedades jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_p app.planilla;
  v_persona uuid;
  v_n jsonb;
  v_c app.planilla_concepto;
  v_imp numeric;
  v_deuda uuid;
  v_lista jsonb := '[]'::jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.planilla_candado(v_org);
  select * into v_p from app.planilla p where p.org_id = v_org and p.id = p_planilla;
  if not found then
    raise exception 'la planilla no existe' using errcode = 'P0002';
  end if;
  if v_p.estado <> 'borrador' then
    raise exception 'Esta planilla ya no se puede cambiar: está %.', v_p.estado using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_p.clase <> 'mensual' then
    raise exception 'el aguinaldo no lleva ingresos ni descuentos' using errcode = 'P0001';
  end if;
  select t.persona_id into v_persona from app.trabajador t
  where t.org_id = v_org and t.id = p_trabajador and t.fecha_ingreso <= (v_p.mes + interval '1 month - 1 day')::date and (t.fecha_retiro is null or t.fecha_retiro >= v_p.mes);
  if not found then
    raise exception 'el trabajador no trabajó ese mes' using errcode = 'P0002';
  end if;
  if p_dias not between 0 and 30 then
    raise exception 'los días van de 0 a 30' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_novedades) is distinct from 'array' or jsonb_array_length(p_novedades) > 20 then
    raise exception 'los ingresos y descuentos son una lista de hasta 20' using errcode = 'P0001';
  end if;
  for v_n in select value from jsonb_array_elements(p_novedades) loop
    if jsonb_typeof(v_n) <> 'object' then
      raise exception 'cada ingreso o descuento es un objeto' using errcode = 'P0001';
    end if;
    perform app.obl_claves(v_n, array['concepto', 'importe', 'obligacion_id'], 'el ingreso o descuento');
    select * into v_c from app.planilla_concepto k where k.org_id = v_org and k.codigo = v_n ->> 'concepto' and k.activo and k.modo = 'fijo';
    if not found then
      raise exception 'el concepto % no existe, está apagado o se calcula solo', v_n ->> 'concepto' using errcode = 'P0001';
    end if;
    v_imp := app.num_json(v_n -> 'importe', 'importe', 2);
    if v_imp is null or v_imp <= 0 or v_imp > 1000000 then
      raise exception 'el importe de «%» debe ser mayor que cero', v_c.nombre using errcode = 'P0001';
    end if;
    v_deuda := app.obl_uuid(v_n -> 'obligacion_id', 'obligacion_id', false);
    if v_deuda is not null then
      if v_c.clase <> 'descuento' then
        raise exception 'solo un descuento baja una deuda' using errcode = 'P0001';
      end if;
      if not exists (select 1 from app.obligacion d where d.org_id = v_org and d.id = v_deuda and d.persona_id = v_persona and d.tipo = 'cobrar' and d.moneda = 'BOB')
         or exists (select 1 from app.deuda_hojas h where h.org_id = v_org and h.obligacion_id = v_deuda) then
        raise exception 'se descuenta una deuda en bolivianos de la misma persona, que no sea de hojas' using errcode = 'P0001';
      end if;
      if exists (select 1 from jsonb_array_elements(v_lista) x where x ->> 'obligacion_id' = v_deuda::text) then
        raise exception 'la misma deuda está dos veces' using errcode = 'P0001';
      end if;
    end if;
    v_lista := v_lista || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('concepto', v_c.codigo, 'importe', v_imp, 'obligacion_id', v_deuda)));
  end loop;
  insert into app.planilla_linea (org_id, planilla_id, trabajador_id, dias, novedades) values (v_org, p_planilla, p_trabajador, p_dias, v_lista)
  on conflict (planilla_id, trabajador_id) do update set dias = excluded.dias, novedades = excluded.novedades;
end $$;

-- En el aguinaldo se corrigen los días del año y el promedio; vacíos, los calcula el sistema.
create function public.guardar_aguinaldo_linea(p_planilla uuid, p_trabajador uuid, p_dias int, p_promedio numeric, p_motivo text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.planilla_candado(v_org);
  if not exists (select 1 from app.planilla p where p.org_id = v_org and p.id = p_planilla and p.clase = 'aguinaldo' and p.estado = 'borrador') then
    raise exception 'Este aguinaldo ya no se puede cambiar.' using errcode = 'P0001', hint = 'recargar';
  end if;
  if not exists (select 1 from app.aguinaldo_calculo(v_org, p_planilla) k where k.trabajador_id = p_trabajador) then
    raise exception 'el trabajador no está en este aguinaldo' using errcode = 'P0002';
  end if;
  if p_dias not between 0 and 360 then
    raise exception 'los días del año van de 0 a 360' using errcode = 'P0001';
  end if;
  if p_promedio is not null and not (p_promedio > 0 and p_promedio <= 1000000 and p_promedio = round(p_promedio, 2)) then
    raise exception 'el promedio debe ser mayor que cero, con hasta 2 decimales' using errcode = 'P0001';
  end if;
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'de dónde sale el promedio', 200, p_promedio is not null);
  insert into app.planilla_linea (org_id, planilla_id, trabajador_id, dias, promedio, promedio_motivo)
  values (v_org, p_planilla, p_trabajador, p_dias, p_promedio, case when p_promedio is not null then v_motivo end)
  on conflict (planilla_id, trabajador_id) do update set dias = excluded.dias, promedio = excluded.promedio, promedio_motivo = excluded.promedio_motivo;
end $$;

-- ---------------------------------------------------------------- consulta
create function public.planillas() returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
begin
  perform app.exigir_rol('ADM', 'CON');
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'clase', p.clase, 'mes', p.mes, 'estado', p.estado, 'total', p.total, 'anulada_motivo', p.anulada_motivo,
             'trabajadores', (select count(*) from app.planilla_linea l where l.org_id = v_org and l.planilla_id = p.id and l.resultado is not null),
             'por_pagar', case when p.estado = 'aprobada' then (select coalesce(sum(s.bs), 0) from app.planilla_linea l
                 cross join lateral app.obligacion_saldo(v_org, l.obligacion_id) s where l.org_id = v_org and l.planilla_id = p.id and l.obligacion_id is not null) end)
           order by p.mes desc, p.created_at desc)
    from app.planilla p where p.org_id = v_org), '[]');
end $$;

create function public.planilla_ver(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_p app.planilla;
  v_lineas jsonb;
begin
  perform app.exigir_rol('ADM', 'CON');
  select * into v_p from app.planilla p where p.org_id = v_org and p.id = p_id;
  if not found then
    return null;
  end if;
  if v_p.estado = 'borrador' then
    select coalesce(jsonb_agg(jsonb_build_object('trabajador_id', k.trabajador_id, 'resultado', k.resultado, 'error', k.error, 'aviso', k.aviso,
             'dias', l.dias, 'promedio', l.promedio, 'promedio_motivo', l.promedio_motivo, 'novedades', coalesce(l.novedades, '[]'),
             'deudas', app.planilla_deudas(v_org, k.persona_id)) order by k.resultado ->> 'nombre', k.resultado ->> 'ingreso'), '[]')
    into v_lineas
    from app.planilla_calculo(v_org, p_id) k
    left join app.planilla_linea l on l.org_id = v_org and l.planilla_id = p_id and l.trabajador_id = k.trabajador_id;
  else
    select coalesce(jsonb_agg(jsonb_build_object('trabajador_id', l.trabajador_id, 'resultado', l.resultado, 'obligacion_id', l.obligacion_id,
             'deuda', (select d.codigo from app.obligacion d where d.org_id = v_org and d.id = l.obligacion_id),
             'por_pagar', (select s.bs from app.obligacion_saldo(v_org, l.obligacion_id) s)) order by l.resultado ->> 'nombre', l.resultado ->> 'ingreso'), '[]')
    into v_lineas
    from app.planilla_linea l where l.org_id = v_org and l.planilla_id = p_id and l.resultado is not null;
  end if;
  return jsonb_build_object('id', v_p.id, 'clase', v_p.clase, 'mes', v_p.mes, 'estado', v_p.estado, 'fecha', v_p.fecha, 'total', v_p.total, 'asiento_id', v_p.asiento_id,
    'asiento_numero', (select a.numero from app.asiento a where a.org_id = v_org and a.id = v_p.asiento_id), 'anulada_motivo', v_p.anulada_motivo,
    'encabezado', (select o.boleta_encabezado from app.org o where o.id = v_org),
    'aprobada_por', (select u.email from auth.users u where u.id = v_p.aprobada_por), 'lineas', v_lineas,
    'sin_cuenta', case when v_p.estado = 'borrador' then app.planilla_sin_cuenta(v_org, v_p.clase, v_lineas) end,
    'huella', case when v_p.estado = 'borrador' then app.planilla_huella(v_lineas) end,
    'faltan', case when v_p.estado = 'aprobada' then app.planilla_faltan(v_org, p_id) end,
    -- Finiquitos aprobados cuyo promedio salió de este mes: anularla no los cambia.
    'en_promedio', (select string_agg(f.resultado ->> 'nombre', ', ' order by f.resultado ->> 'nombre')
                    from app.finiquito f join app.planilla_linea l on l.org_id = f.org_id and l.trabajador_id = f.trabajador_id
                    where v_p.clase = 'mensual' and f.org_id = v_org and f.estado = 'aprobado' and l.planilla_id = p_id
                      and exists (select 1 from jsonb_array_elements(f.resultado -> 'planillas') m
                                  where (m ->> 'mes')::date = v_p.mes and (m ->> 'ganado')::numeric = (l.resultado ->> 'ganado')::numeric)),
    'conceptos', (select coalesce(jsonb_agg(jsonb_build_object('codigo', k.codigo, 'nombre', k.nombre, 'clase', k.clase) order by k.clase desc, k.nombre), '[]')
                  from app.planilla_concepto k where k.org_id = v_org and k.activo and k.modo = 'fijo'));
end $$;

-- ---------------------------------------------------------------- aprobar
create function public.aprobar_planilla(p_id uuid, p_huella text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_p app.planilla;
  v_hoy date := app.hoy(v_org);
  v_fecha date;
  v_calc jsonb;
  v_total numeric;
  v_txt text;
  v_que text;
  v_liq text;
  v_l jsonb;
  v_i jsonb;
  v_lin jsonb;
  v_debe jsonb;
  v_haber jsonb := '[]'::jsonb;
  v_movs jsonb := '[]'::jsonb;
  v_asi uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.planilla_candado(v_org);
  select * into v_p from app.planilla p where p.org_id = v_org and p.id = p_id;
  if not found then
    raise exception 'la planilla no existe' using errcode = 'P0002';
  end if;
  if v_p.estado <> 'borrador' then
    raise exception 'Esta planilla ya está %.', v_p.estado using errcode = 'P0001', hint = 'recargar';
  end if;
  v_fecha := least((v_p.mes + interval '1 month - 1 day')::date, v_hoy); -- los sueldos de un mes en curso se aprueban con fecha de hoy
  perform app.exigir_periodo_abierto(v_org, v_fecha);
  -- Se calcula una sola vez: lo que se guarda, lo que se debe y el asiento salen de aquí.
  select jsonb_agg(jsonb_build_object('trabajador_id', k.trabajador_id, 'persona_id', k.persona_id, 'resultado', k.resultado)),
         sum((k.resultado ->> 'liquido')::numeric), min(k.resultado ->> 'nombre' || ': ' || k.error)
  into v_calc, v_total, v_txt from app.planilla_calculo(v_org, p_id) k;
  if v_txt is not null then
    raise exception '%', v_txt using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_calc is null or not exists (select 1 from jsonb_array_elements(v_calc) x where (x -> 'resultado' ->> 'ganado')::numeric > 0) then
    raise exception 'La planilla no tiene nada que pagar.' using errcode = 'P0001';
  end if;
  if app.planilla_huella(v_calc) is distinct from p_huella then
    raise exception 'El cálculo cambió desde que abriste la página: recárgala y revisa los importes.' using errcode = 'P0001', hint = 'recargar';
  end if;
  v_txt := app.planilla_sin_cuenta(v_org, v_p.clase, v_calc);
  if v_txt is not null then
    raise exception 'Falta elegir la cuenta de: %. Se eligen en Configuración, Planillas.', v_txt using errcode = 'P0001';
  end if;
  v_que := case v_p.clase when 'mensual' then 'Sueldo de ' || app.planilla_mes(v_p.mes) else 'Aguinaldo de ' || extract(year from v_p.mes) end;
  select c.cuenta_codigo into v_liq from app.planilla_cuenta c where c.org_id = v_org and c.rubro = case v_p.clase when 'mensual' then 'liquido' else 'beneficios' end;

  -- Las deudas que se descuentan, en orden, antes de tomar números.
  perform 1 from app.obligacion d where d.org_id = v_org and d.id in (select (i ->> 'obligacion_id')::uuid from jsonb_array_elements(v_calc) x, jsonb_array_elements(x -> 'resultado' -> 'conceptos') i)
  order by d.id for update;
  select min(i ->> 'deuda') into v_txt from (select i from jsonb_array_elements(v_calc) x, jsonb_array_elements(x -> 'resultado' -> 'conceptos') i where i ? 'obligacion_id') y
  where (select count(*) from jsonb_array_elements(v_calc) x, jsonb_array_elements(x -> 'resultado' -> 'conceptos') z where z ->> 'obligacion_id' = y.i ->> 'obligacion_id') > 1;
  if v_txt is not null then
    raise exception 'La deuda % se descuenta en dos filas: deja una sola.', v_txt using errcode = 'P0001';
  end if;
  for v_l in select value from jsonb_array_elements(v_calc) loop
    for v_i in select value from jsonb_array_elements(v_l -> 'resultado' -> 'conceptos') where value ? 'obligacion_id' loop
      v_haber := v_haber || jsonb_build_array(app.planilla_descuento(v_org, (v_l ->> 'persona_id')::uuid, (v_i ->> 'obligacion_id')::uuid, (v_i ->> 'importe')::numeric, v_fecha, v_l -> 'resultado' ->> 'nombre'));
      v_movs := v_movs || jsonb_build_array(jsonb_build_object('id', v_i -> 'obligacion_id', 'clase', 'aplicacion', 'importe', v_i -> 'importe'));
    end loop;
    insert into app.planilla_linea (org_id, planilla_id, trabajador_id, resultado) values (v_org, p_id, (v_l ->> 'trabajador_id')::uuid, v_l -> 'resultado')
    on conflict (planilla_id, trabajador_id) do update set resultado = excluded.resultado;
    if (v_l -> 'resultado' ->> 'liquido')::numeric > 0 then
      v_lin := app.planilla_deuda(v_org, (v_l ->> 'persona_id')::uuid, v_liq, (v_l -> 'resultado' ->> 'liquido')::numeric, v_fecha, v_que);
      update app.planilla_linea l set obligacion_id = (v_lin ->> 'obligacion_id')::uuid where l.org_id = v_org and l.planilla_id = p_id and l.trabajador_id = (v_l ->> 'trabajador_id')::uuid;
      v_haber := v_haber || jsonb_build_array(v_lin);
      v_movs := v_movs || jsonb_build_array(jsonb_build_object('id', v_lin -> 'obligacion_id', 'clase', 'origen', 'importe', v_l -> 'resultado' -> 'liquido'));
    end if;
  end loop;

  -- Lo ganado al Debe y lo retenido al Haber, sumado por cuenta y fondo.
  with t as (
    select 'debe' as lado, case v_p.clase when 'mensual' then 'haber' else 'aguinaldo' end as rubro, (x -> 'resultado' ->> 'haber')::numeric as importe from jsonb_array_elements(v_calc) x
    union all
    select case i ->> 'clase' when 'ingreso' then 'debe' else 'haber' end, 'c:' || (i ->> 'codigo'), (i ->> 'importe')::numeric
    from jsonb_array_elements(v_calc) x, jsonb_array_elements(x -> 'resultado' -> 'conceptos') i where not i ? 'obligacion_id'),
  s as (select t.lado, c.cuenta_codigo, c.fondo, sum(t.importe) as importe from t join app.planilla_cuenta c on c.org_id = v_org and c.rubro = t.rubro group by 1, 2, 3 having sum(t.importe) > 0)
  select coalesce(jsonb_agg(app.obl_contrapartida(v_org, s.cuenta_codigo, s.fondo, v_fecha) || jsonb_build_object(s.lado, s.importe) order by s.cuenta_codigo) filter (where s.lado = 'debe'), '[]'),
         v_haber || coalesce(jsonb_agg(app.obl_contrapartida(v_org, s.cuenta_codigo, s.fondo, v_fecha) || jsonb_build_object(s.lado, s.importe) order by s.cuenta_codigo) filter (where s.lado = 'haber'), '[]')
  into v_debe, v_haber from s;
  v_asi := app.crear_asiento(v_fecha, 'ajuste', case v_p.clase when 'mensual' then 'Planilla de sueldos de ' || app.planilla_mes(v_p.mes) else 'Planilla de aguinaldos de ' || extract(year from v_p.mes) end, v_debe || v_haber);
  insert into app.obligacion_movimiento (org_id, obligacion_id, clase, asiento_id, importe, clave, huella)
  select v_org, (m ->> 'id')::uuid, m ->> 'clase', v_asi, (m ->> 'importe')::numeric, 'planilla:' || p_id || ':' || (m ->> 'id'), md5(m::text) from jsonb_array_elements(v_movs) m;
  update app.planilla p set estado = 'aprobada', fecha = v_fecha, total = v_total, asiento_id = v_asi, aprobada_por = auth.uid() where p.org_id = v_org and p.id = p_id;
  return jsonb_build_object('asiento_id', v_asi, 'numero', (select a.numero from app.asiento a where a.org_id = v_org and a.id = v_asi), 'fecha', v_fecha, 'total', v_total);
end $$;

-- Con la misma fecha: así la planilla corregida del mismo mes no deja el gasto dos veces en ese mes.
create function public.anular_planilla(p_id uuid, p_motivo text) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_motivo text;
  v_p app.planilla;
  v_txt text;
  v_rev uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 200, true);
  perform app.planilla_candado(v_org);
  select * into v_p from app.planilla p where p.org_id = v_org and p.id = p_id;
  if not found then
    raise exception 'la planilla no existe' using errcode = 'P0002';
  end if;
  if v_p.estado = 'anulada' then
    raise exception 'Esta planilla ya está anulada.' using errcode = 'P0001', hint = 'recargar';
  end if;
  if v_p.asiento_id is not null then
    -- Quien se retiró después de cobrar el aguinaldo ya no entraría en la planilla rehecha, y su finiquito aprobado no lo incluye.
    select string_agg(f.resultado ->> 'nombre', ', ' order by f.resultado ->> 'nombre') into v_txt
    from app.planilla_linea l join app.finiquito f on f.org_id = l.org_id and f.trabajador_id = l.trabajador_id
    where v_p.clase = 'aguinaldo' and l.org_id = v_org and l.planilla_id = p_id and l.obligacion_id is not null and f.estado = 'aprobado'
      and date_trunc('year', (f.resultado ->> 'retiro')::date) = date_trunc('year', v_p.mes);
    if v_txt is not null then
      raise exception 'El finiquito de % cuenta con este aguinaldo: anula primero ese finiquito.', v_txt using errcode = 'P0001';
    end if;
    perform app.exigir_periodo_abierto(v_org, v_p.fecha);
    perform 1 from app.obligacion d where d.org_id = v_org and d.id in (select m.obligacion_id from app.obligacion_movimiento m where m.org_id = v_org and m.asiento_id = v_p.asiento_id)
    order by d.id for update;
    perform app.planilla_sin_pagos(v_org, array(select l.obligacion_id from app.planilla_linea l where l.org_id = v_org and l.planilla_id = p_id and l.obligacion_id is not null));
    v_rev := app.revertir_asiento(v_p.asiento_id, v_p.fecha, 'Anulación: ' || v_motivo);
  end if;
  perform app.fijar_contexto_auditoria(v_motivo);
  update app.planilla p set estado = 'anulada', anulada_motivo = v_motivo, anulacion_id = v_rev where p.org_id = v_org and p.id = p_id;
end $$;

revoke all on function public.planilla_cuentas(), public.guardar_planilla_cuenta(text, text, text), public.guardar_boleta_encabezado(text[]), public.abrir_planilla(date, text), public.guardar_planilla_linea(uuid, uuid, int, jsonb), public.guardar_aguinaldo_linea(uuid, uuid, int, numeric, text),
  public.planillas(), public.planilla_ver(uuid), public.aprobar_planilla(uuid, text), public.anular_planilla(uuid, text) from public, anon;
grant execute on function public.planilla_cuentas(), public.guardar_planilla_cuenta(text, text, text), public.guardar_boleta_encabezado(text[]), public.abrir_planilla(date, text), public.guardar_planilla_linea(uuid, uuid, int, jsonb), public.guardar_aguinaldo_linea(uuid, uuid, int, numeric, text),
  public.planillas(), public.planilla_ver(uuid), public.aprobar_planilla(uuid, text), public.anular_planilla(uuid, text) to authenticated;

-- ---------------------------------------------------------------- lo que ya existía
-- Los sueldos tampoco se leen por la bitácora: ahí entran también el delegado y los fiscalizadores.
do $do$
begin
  execute format('create or replace function app.bitacora_ocultas(p_rol app.rol) returns text[] language sql immutable set search_path = '''' as %L',
    'select (' || (select rtrim(btrim(f.prosrc, E' \n'), ';') from pg_catalog.pg_proc f where f.oid = 'app.bitacora_ocultas(app.rol)'::regprocedure)
    || ') || case when p_rol in (''ADM'', ''CON'') then array[]::text[] else array[''planilla'', ''planilla_linea''] end');
end $do$;

do $$
declare
  v_def text;
begin
  create or replace function pg_temp.parchar(p_def text, p_antes text, p_despues text) returns text language plpgsql as $f$
  begin
    if (length(p_def) - length(replace(p_def, p_antes, ''))) / length(p_antes) <> 1 then
      raise exception 'cambió una función que la planilla ajusta: revisar esta migración (%)', left(p_antes, 60);
    end if;
    return replace(p_def, p_antes, p_despues);
  end $f$;

  -- Un sueldo no se anula suelto desde Cuentas: el asiento es de toda la planilla.
  v_def := pg_get_functiondef('public.anular_asiento_obligacion(uuid, text)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '  if v_a.tipo <> ''ajuste'' then', '  if exists (select 1 from app.planilla p where p.org_id = v_org and p.asiento_id = p_asiento_id) then
    raise exception ''Este asiento es de una planilla: se anula en Contabilidad, Planillas.'' using errcode = ''P0001'';
  end if;
  if v_a.tipo <> ''ajuste'' then');
  execute v_def;

  -- Dónde se usa cada cuenta sale de un solo lugar: con p_codigo nulo devuelve todas, así que el renglón trae su código.
  v_def := pg_get_functiondef('app.cuentas_usos(uuid, text)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '    select v.codigo, ''los activos fijos de «''', '    select c.cuenta_codigo, ''la planilla de sueldos'' from app.planilla_cuenta c where c.org_id = p_org
    union
    select v.codigo, ''los activos fijos de «''');
  execute v_def;

  -- Sus cuentas tampoco cambian de código al pasar de plan.
  v_def := pg_get_functiondef('app.cuenta_codigo_fijo(uuid, text)'::regprocedure);
  v_def := pg_temp.parchar(v_def, '    (select ''arqueo de caja''', '    (select ''planilla de sueldos'' from app.planilla_cuenta c where c.org_id = p_org and c.cuenta_codigo = p_codigo limit 1),
    (select ''arqueo de caja''');
  execute v_def;
end $$;
