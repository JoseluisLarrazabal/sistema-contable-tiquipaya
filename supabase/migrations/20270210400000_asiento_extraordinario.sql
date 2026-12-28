-- Asientos extraordinarios (CTO, 28-dic-2026; docs/plan-asiento-manual.md, última sección).
-- El asiento manual admite las cuentas reservadas (caja, banco, deuda, inventario y ahorro). Mueve el libro y nunca el detalle
-- (caja_movimiento, obligacion_movimiento, inventario_movimiento, existencia): lo que compara los dos lados lo descuenta o lo explica.
-- app.cuenta_reservada no cambia: apertura, conceptos, traspasos, cierre, activos, planilla y plan siguen sin esas cuentas.
-- Cada cambio se aplica sobre la definición vigente y exige exactamente una coincidencia.

create function pg_temp.parchar_extra(p_funcion regprocedure, variadic p_pares text[]) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
  i int;
begin
  for i in 1 .. array_length(p_pares, 1) by 2 loop
    if (length(v_def) - length(replace(v_def, p_pares[i], ''))) / length(p_pares[i]) <> 1 then
      raise exception '% cambió: revisar la migración de asientos extraordinarios («%»)', p_funcion, p_pares[i];
    end if;
    v_def := replace(v_def, p_pares[i], p_pares[i + 1]);
  end loop;
  execute v_def;
end $$;

-- ---------------------------------------------------------------- ayudas
-- Los asientos escritos a mano y sus anulaciones: ninguno de los dos tiene detalle.
create function app.asientos_manuales_ids(p_org uuid) returns setof uuid
language sql stable security definer set search_path = ''
as $$
  select m.asiento_id from app.asiento_manual m where m.org_id = p_org
  union all
  select r.id from app.asiento_manual m join app.asiento r on r.org_id = m.org_id and r.revierte_a = m.asiento_id where m.org_id = p_org
$$;
revoke execute on function app.asientos_manuales_ids(uuid) from public, anon, authenticated;

-- Extraordinario: escrito a mano (o su anulación) y con alguna cuenta reservada.
create function app.asiento_extraordinario(p_org uuid, p_asiento uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.asiento a join app.asiento_manual m on m.org_id = a.org_id and m.asiento_id in (a.id, a.revierte_a)
                 where a.org_id = p_org and a.id = p_asiento)
     and exists (select 1 from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
                 where l.org_id = p_org and l.asiento_id = p_asiento and app.cuenta_reservada(p_org, c.codigo) is not null)
$$;
revoke execute on function app.asiento_extraordinario(uuid, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- registrar
-- El traspaso entre fondos usa esta misma función (clave «fondo:») y sigue sin admitir esas cuentas.
-- La marca app.asiento_manual avisa a app.asiento_linea_validar: la fila de app.asiento_manual se inserta después de las líneas.
select pg_temp.parchar_extra('public.registrar_asiento_manual(text, jsonb)',
  $a$    if r.reservada = 'caja' then
      raise exception 'línea %: la cuenta % es de caja o banco: el dinero se mueve con recibo, egreso o traspaso', r.n, r.codigo using errcode = 'P0001';
    elsif r.reservada = 'deuda' then
      raise exception 'línea %: la cuenta % lleva el saldo por deuda: se ajusta en Cuentas, desde la ficha de la deuda', r.n, r.codigo using errcode = 'P0001';
    elsif r.reservada = 'inventario' then
      raise exception 'línea %: la cuenta % es de inventario: se ajusta en Materiales, «Contar y ajustar»', r.n, r.codigo using errcode = 'P0001';
    elsif r.reservada = 'ahorro' then
      raise exception 'línea %: la cuenta % es del ahorro de los afiliados: se corrige en Consulta de ahorros, desde el depósito', r.n, r.codigo using errcode = 'P0001';
    end if;
$a$, $b$    if p_clave like 'fondo:%' and r.reservada is not null then
      raise exception 'línea %: la cuenta % lleva su detalle en otro apartado: no sirve para un traspaso entre fondos. Elige otra cuenta del traspaso', r.n, r.codigo using errcode = 'P0001';
    end if;
$b$,
  'v_id := app.crear_asiento(', $b$perform set_config('app.asiento_manual', v_org::text, true);
  v_id := app.crear_asiento($b$,
  'insert into app.asiento_manual (org_id, asiento_id, clave, huella, respaldo)', $b$perform set_config('app.asiento_manual', '', true);
  insert into app.asiento_manual (org_id, asiento_id, clave, huella, respaldo)$b$);

-- Las líneas sin detalle: solo las de un asiento manual, su anulación y (en deudas) el paso de esos saldos a un plan nuevo.
select pg_temp.parchar_extra('app.asiento_linea_validar()',
  'v_d app.obligacion;', $b$v_d app.obligacion;
  v_manual boolean;$b$,
  'v_rev := v_a.revierte_a is not null;', $b$v_rev := v_a.revierte_a is not null;
  v_manual := coalesce(current_setting('app.asiento_manual', true), '') = new.org_id::text
    or exists (select 1 from app.asiento_manual m where m.org_id = new.org_id and m.asiento_id = v_a.revierte_a);$b$,
  $a$and not (v_a.tipo = 'ajuste' and v_c.moneda = 'USD' and new.importe_me = 0) then$a$,
  $b$and not (v_a.tipo = 'ajuste' and v_c.moneda = 'USD' and new.importe_me = 0) and not v_manual then$b$,
  $a$  if found then
    if new.obligacion_id is null then$a$,
  $b$  if found and not (new.obligacion_id is null and (v_manual or v_a.tipo = 'traspaso_plan' and exists (
       select 1 from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
       where l.org_id = new.org_id and c.codigo = v_c.codigo and l.asiento_id in (select app.asientos_manuales_ids(new.org_id))))) then
    if new.obligacion_id is null then$b$);

-- ---------------------------------------------------------------- lo que el formulario ofrece
-- Todas las cuentas imputables y activas, con su grupo reservado. «banco» y «sin_alta» (de «Disponibilidades», sin caja ni banco que la use)
-- aparte de «caja» solo para decir a dónde ir.
select pg_temp.parchar_extra('public.asiento_manual_opciones()',
  $a$'persona', c.requiere_auxiliar) order by$a$,
  $b$'persona', c.requiere_auxiliar,
                                          'reservada', case when exists (select 1 from app.caja k where k.org_id = v_org and k.tipo = 'banco' and k.cuenta_codigo = c.codigo)
                                                            then 'banco'
                                                          when app.cuenta_reservada(v_org, c.codigo) = 'caja' and not exists (select 1 from app.caja k
                                                                 where k.org_id = v_org and (starts_with(c.codigo, k.cuenta_codigo) or starts_with(k.cuenta_codigo, c.codigo)))
                                                            then 'sin_alta' else app.cuenta_reservada(v_org, c.codigo) end) order by$b$,
  ' and app.cuenta_reservada(v_org, c.codigo) is null), ''[]''::jsonb)', '), ''[]''::jsonb)');

select pg_temp.parchar_extra('public.asientos_manuales(date)',
  $a$'respaldo', m.respaldo,$a$, $b$'respaldo', m.respaldo, 'extraordinario', app.asiento_extraordinario(v_org, a.id),$b$);

select pg_temp.parchar_extra('public.asiento_ficha(uuid)',
  $a$'motivo', o.motivo,$a$, $b$'motivo', o.motivo, 'extraordinario', nullif(app.asiento_extraordinario(v_org, a.id), false),$b$);

-- ---------------------------------------------------------------- guardas y cálculos que miran el libro
-- Existencias contra libro: se descuentan las líneas de los asientos manuales. Cualquier otro descuadre se sigue rechazando.
select pg_temp.parchar_extra('app.inventario_cuadra()',
  'where l.org_id = new.org_id and c.codigo = v_cod) then',
  'where l.org_id = new.org_id and c.codigo = v_cod and l.asiento_id not in (select app.asientos_manuales_ids(new.org_id))) then');

-- Dar de alta una caja o un banco en una cuenta de «Disponibilidades» que ya tiene un asiento a mano: lo escrito a mano no la ocupa. Solo para
-- la cuenta nueva que se asigna. Para la que la caja ya tiene, las deudas y el inventario sigue contando cualquier línea (app.cuenta_con_lineas):
-- sacar la cuenta del control de saldos borraría la diferencia y cambiaría los flujos pasados.
create function app.cuenta_ocupada(p_org uuid, p_codigo text) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
                 where l.org_id = p_org and c.codigo = p_codigo
                   and (app.cuenta_reservada(p_org, p_codigo) is distinct from 'caja' or l.asiento_id not in (select app.asientos_manuales_ids(p_org))));
$$;
revoke execute on function app.cuenta_ocupada(uuid, text) from public, anon, authenticated;

select pg_temp.parchar_extra('public.guardar_caja(text, text, text, text, text)',
  'if app.cuenta_con_lineas(v_org, p_cuenta_codigo) then', 'if app.cuenta_ocupada(v_org, p_cuenta_codigo) then');
-- El banco la pregunta dos veces por la cuenta nueva: al cambiarla y al crearlo.
select pg_temp.parchar_extra('public.guardar_cuenta_bancaria(text, text, text, text, text, text, text)',
  'elsif app.cuenta_con_lineas(v_org, p_cuenta_codigo) then', 'elsif app.cuenta_ocupada(v_org, p_cuenta_codigo) then',
  'if app.cuenta_con_lineas(v_org, p_cuenta_codigo) then', 'if app.cuenta_ocupada(v_org, p_cuenta_codigo) then');

-- La reserva de una cuenta de ahorro sale de las reglas de los conceptos de ahorro: con un asiento a mano dentro (también anulado) no se puede
-- quitar, ni borrando la regla ni cambiando la naturaleza del concepto. El candado del plan espera al asiento manual en curso (lo toma exclusivo).
-- En guardar_regla, una versión sin usar de la misma fecha se borra y se recrea: con un asiento dentro queda como reemplazada, igual que una usada.
select pg_temp.parchar_extra('public.guardar_regla(text, text, text, date, jsonb)',
  'select k.id, k.importe_libre into v_k, v_libre', $b$if exists (select 1 from app.concepto k where k.org_id = v_org and k.codigo = p_concepto and k.naturaleza = 'ahorro') then
    perform app.bloquear_plan_compartido(v_org); -- antes que el concepto, como guardar_regla_simple
  end if;
  select k.id, k.importe_libre into v_k, v_libre$b$,
  'delete from app.regla_linea where regla_id = v_regla;', $b$if exists (select 1 from app.concepto k
                 join app.regla_linea l on l.org_id = v_org and l.regla_id = v_regla and l.importe <> 'diferencia_cambio'
                 join app.cuenta c on c.org_id = v_org and c.codigo = l.cuenta_codigo
                 join app.asiento_linea m on m.org_id = v_org and m.cuenta_id = c.id
                 where k.id = v_k and k.naturaleza = 'ahorro' and m.asiento_id in (select app.asientos_manuales_ids(v_org))) then
        raise sqlstate '23503'; -- por el mismo camino que una regla usada
      end if;
      delete from app.regla_linea where regla_id = v_regla;$b$);

-- guardar_tarifa llama a guardar_regla con el concepto ya bloqueado: toma antes los mismos candados.
select pg_temp.parchar_extra('public.guardar_tarifa(text, date, numeric, boolean, jsonb)',
  'select * into v_k from app.concepto k', $b$if exists (select 1 from app.concepto k where k.org_id = v_org and k.codigo = p_concepto and k.naturaleza = 'ahorro') then
    perform app.bloquear_plan_compartido(v_org);
  end if;
  select * into v_k from app.concepto k$b$);

-- Si otro concepto de ahorro tiene una regla con la misma cuenta, la cuenta sigue reservada: no hace falta frenar.
select pg_temp.parchar_extra('public.guardar_concepto(text, text, text, text, text, boolean, boolean, boolean, text[], boolean, boolean)',
  'select c.id, c.naturaleza, c.importe_libre, c.precio_estable into v_id', $b$if p_naturaleza <> 'ahorro' and exists (select 1 from app.concepto c where c.org_id = v_org and lower(c.codigo) = lower(p_codigo) and c.naturaleza = 'ahorro') then
    perform pg_advisory_xact_lock_shared(hashtextextended('plan_cuentas:' || v_org::text, 0));
  end if;
  select c.id, c.naturaleza, c.importe_libre, c.precio_estable into v_id$b$,
  '-- CC-01: un reparto por fondo', $b$if found and v_nat = 'ahorro' and p_naturaleza <> 'ahorro' and exists (
       select 1 from app.regla_contable q
       join app.regla_linea l on l.org_id = q.org_id and l.regla_id = q.id and l.importe <> 'diferencia_cambio'
       join app.cuenta c on c.org_id = q.org_id and c.codigo = l.cuenta_codigo
       join app.asiento_linea m on m.org_id = c.org_id and m.cuenta_id = c.id
       where q.org_id = v_org and q.concepto_id = v_id and m.asiento_id in (select app.asientos_manuales_ids(v_org))
         and not exists (select 1 from app.concepto k
                         join app.regla_contable o on o.org_id = k.org_id and o.concepto_id = k.id
                         join app.regla_linea x on x.org_id = o.org_id and x.regla_id = o.id and x.importe <> 'diferencia_cambio'
                         where k.org_id = v_org and k.id <> v_id and k.naturaleza = 'ahorro' and x.cuenta_codigo = l.cuenta_codigo)) then
    raise exception 'la cuenta de ahorro del concepto % tiene un asiento extraordinario (cuenta aunque esté anulado): su naturaleza no cambia', p_codigo
      using errcode = 'P0001';
  end if;
  -- CC-01: un reparto por fondo$b$);

-- Guardar otra versión de la regla del ahorro no se frena por un asiento extraordinario en la cuenta que ya es del ahorro.
select pg_temp.parchar_extra('app.ahorro_sin_asiento_manual()',
  'select x into v_codigo from unnest(v_codigos) x
  where exists (', $b$select x into v_codigo from unnest(v_codigos) x
  where not exists (select 1 from app.concepto k
                    join app.regla_contable q on q.org_id = k.org_id and q.concepto_id = k.id
                    join app.regla_linea l on l.org_id = q.org_id and l.regla_id = q.id
                    where k.org_id = new.org_id and k.naturaleza = 'ahorro' and l.cuenta_codigo = x and l.importe <> 'diferencia_cambio')
    and exists ($b$);

-- La devolución comprueba en el libro que el ahorro del socio alcance: lo escrito a mano no es su ahorro. Tras un traspaso de plan, lo escrito
-- en la versión anterior de la cuenta va dentro del asiento de traspaso, así que también se descuenta, pero solo si ese traspaso ya se hizo:
-- antes, la cuenta nueva no lo tiene. El código es el mismo en los dos planes (el ahorro es de código fijo, app.cuenta_codigo_fijo).
-- «Ya pasó» = hay un traspaso hacia el plan de la cuenta registrado después del asiento (una anulación posterior sigue en la cuenta vieja).
-- «Después»: el número de asiento se asigna con el candado del plan tomado, así que ordena dentro del año; entre años, la hora de registro.
create function app.ahorro_a_mano_pasado(p_org uuid, p_cuenta uuid, p_persona uuid, p_moneda text) returns numeric
language sql stable security definer set search_path = ''
as $$
  select coalesce(sum(sign(m.haber - m.debe) * case p_moneda when 'USD' then coalesce(m.importe_me, 0) else m.haber + m.debe end), 0)
  from app.cuenta r
  join app.plan_cuentas n on n.org_id = p_org and n.id = r.plan_id
  join app.cuenta q on q.org_id = p_org and q.codigo = r.codigo
  join app.plan_cuentas p on p.org_id = p_org and p.id = q.plan_id and p.vigente_desde < n.vigente_desde
  join app.asiento_linea m on m.org_id = p_org and m.cuenta_id = q.id and m.persona_id is not distinct from p_persona
  join app.asiento a on a.org_id = p_org and a.id = m.asiento_id
  where r.org_id = p_org and r.id = p_cuenta and m.asiento_id in (select app.asientos_manuales_ids(p_org))
    and exists (select 1 from app.asiento t join app.asiento_linea l on l.org_id = p_org and l.asiento_id = t.id
                join app.cuenta c on c.org_id = p_org and c.id = l.cuenta_id and c.plan_id = r.plan_id
                where t.org_id = p_org and t.tipo = 'traspaso_plan' and case when extract(year from t.fecha) = extract(year from a.fecha) then t.numero > a.numero else t.created_at > a.created_at end)
$$;
revoke execute on function app.ahorro_a_mano_pasado(uuid, uuid, uuid, text) from public, anon, authenticated;

select pg_temp.parchar_extra('public.registrar_devolucion_ahorro(text, jsonb)',
  'and x.persona_id is not distinct from l.persona_id) < 0',
  'and x.persona_id is not distinct from l.persona_id and x.asiento_id not in (select app.asientos_manuales_ids(v_org)))
        - app.ahorro_a_mano_pasado(v_org, l.cuenta_id, l.persona_id, v_moneda) < 0');

-- El ajuste por tipo de cambio escribe líneas con su deuda: un saldo sin deuda en una cuenta de deudas (solo sale de un asiento a mano) no se ajusta.
select pg_temp.parchar_extra('app.cambio_calculo(uuid, date, numeric)',
  'group by c.codigo, c.nombre, l.persona_id',
  'and not (l.obligacion_id is null and exists (select 1 from app.cuenta_deuda d where d.org_id = p_org and d.cuenta_codigo = c.codigo))
    group by c.codigo, c.nombre, l.persona_id');

-- «Resumen del día»: si la caja y los libros difieren justo en lo escrito a mano, se dice.
select pg_temp.parchar_extra('public.resumen_dia(date)',
  $a$'saldo', c.saldo, 'libros', b.libros) order by c.nombre)$a$,
  $b$'saldo', c.saldo, 'libros', b.libros)
           || case when b.libros - b.a_mano = c.saldo then jsonb_build_object('extraordinario', true) else '{}'::jsonb end order by c.nombre)$b$,
  $a$else -l.importe_me end), 0) as libros
    from app.cuenta q$a$,
  $b$else -l.importe_me end), 0) as libros,
           coalesce(sum(case when c.moneda = 'BOB' then l.debe - l.haber when l.debe > 0 then l.importe_me else -l.importe_me end)
                      filter (where a.id in (select app.asientos_manuales_ids(v_org))), 0) as a_mano
    from app.cuenta q$b$);

-- ---------------------------------------------------------------- control de saldos
-- La diferencia de un asiento manual lleva su propia causa, con glosa y respaldo. Una cuenta cuyas diferencias son todas de esas
-- sigue mostrando «no coincide» en sus cifras, pero su estado es «extraordinario» y no entra en «diferencias» (lo que frena el cierre anual).
select pg_temp.parchar_extra('public.conciliacion(date)',
  $a$           case
             when o.id is not null and ao.id is null$a$,
  $b$           case
             when o.id is null and p.nd = 0 and p.clave in (select app.asientos_manuales_ids(v_org)) then 'extraordinario'
             when o.id is not null and ao.id is null$b$,
  $a$order by d.causa = 'sin_asiento',$a$, $b$order by d.causa = 'extraordinario', d.causa = 'sin_asiento',$b$,
  'count(*) as causas, sum(d.lbs - d.dbs) as explicado',
  'count(*) as causas, count(*) filter (where d.causa <> ''extraordinario'') as otras, sum(d.lbs - d.dbs) as explicado',
  'coalesce(o.causas, 0) as causas,', 'coalesce(o.causas, 0) as causas, coalesce(o.otras, 0) as otras,',
  $a$'caja_id', caja.id, 'caja', caja.nombre)) order by d.pos) as movimientos$a$,
  $b$'caja_id', caja.id, 'caja', caja.nombre,
             'glosa', case when d.causa = 'extraordinario' then (select x.glosa from app.asiento x where x.org_id = v_org and x.id = d.asiento_id) end,
             'respaldo', case when d.causa = 'extraordinario' then (select m.respaldo from app.asiento x
                           join app.asiento_manual m on m.org_id = x.org_id and m.asiento_id in (x.id, x.revierte_a)
                           where x.org_id = v_org and x.id = d.asiento_id) end)) order by d.pos) as movimientos$b$,
  $a$as coincide,
           jsonb_strip_nulls$a$,
  $b$as coincide,
           f.causas > 0 and f.otras = 0 and f.sin_explicar = 0 and f.sin_explicar_me = 0 as solo_extra,
           jsonb_strip_nulls$b$,
  $a$'explicado', f.explicado,$a$,
  $b$'estado', case when f.diferencia = 0 and f.diferencia_me = 0 and f.causas = 0 and f.sin_explicar = 0 and f.sin_explicar_me = 0 then 'coincide'
                            when f.causas > 0 and f.otras = 0 and f.sin_explicar = 0 and f.sin_explicar_me = 0 then 'extraordinario'
                            else 'no_coincide' end,
             'explicado', f.explicado,$b$,
  $a$'diferencias', (select count(*) from res where not res.coincide),$a$,
  $b$'diferencias', (select count(*) from res where not res.coincide and not res.solo_extra),
    'extraordinarias', (select count(*) from res where res.solo_extra),$b$);

drop function pg_temp.parchar_extra(regprocedure, text[]);
