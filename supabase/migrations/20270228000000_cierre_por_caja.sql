-- CIERRE POR CAJA (docs/plan-cierre-por-caja.md, parte 2): la auxiliar hace precierre, arqueo y cierre solo de sus cajas.
-- El precierre general frena todo. El parcial frena solo las cajas de su precierre_saldo. Ninguno impide hacer el otro: una caja está en un
-- solo precierre abierto, y el general deja fuera las que tiene un parcial. Se decide con el candado del cierre tomado en exclusiva.
-- Las funciones ya parchadas por migraciones posteriores se cambian sobre su definición vigente; si el texto no está, la migración falla.
create or replace function pg_temp.parchar_caja(p_funcion regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_funcion);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception '% cambió: revisar la migración del cierre por caja («%»)', p_funcion, p_antes;
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- Los cierres que ya existen son generales: el valor por defecto los deja así sin tocar ninguna fila.
alter table app.precierre add column parcial boolean not null default false;
-- La hora real de cada paso: se compara qué se cerró antes (el aviso de feriados y la lista de Contabilidad), y now() es la del inicio de la transacción.
alter table app.precierre alter column created_at set default clock_timestamp();
alter table app.precierre_fin alter column created_at set default clock_timestamp();

-- ============================================================ barrera por caja
-- ¿Un cierre parcial con esa fecha o posterior ya cerró la caja?
create function app.caja_cerrada_parcial(p_org uuid, p_caja uuid, p_fecha date) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.precierre p
    join app.precierre_saldo s on s.org_id = p.org_id and s.precierre_id = p.id and s.caja_id = p_caja
    join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id and f.tipo = 'cierre'
    where p.org_id = p_org and p.parcial and p.fecha >= p_fecha)
$$;
revoke execute on function app.caja_cerrada_parcial(uuid, uuid, date) from public, anon, authenticated;

-- El general de esa fecha no cuenta ni pasa la caja si la tiene un parcial abierto, o uno cerrado de esa fecha o posterior, o uno cuyo
-- pase salió después de esa fecha (ese dinero todavía está en el saldo de ese día y pasaría dos veces).
create function app.caja_fuera_del_general(p_org uuid, p_caja uuid, p_fecha date) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.precierre p
    join app.precierre_saldo s on s.org_id = p.org_id and s.precierre_id = p.id and s.caja_id = p_caja
    left join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id
    where p.org_id = p_org and p.parcial and (f.id is null or f.tipo = 'cierre' and (p.fecha >= p_fecha
      or exists (select 1 from app.cierre_caja c join app.operacion o on o.org_id = c.org_id and o.id = app.pase_actual(c.org_id, c.operacion_id)
                 where c.org_id = p_org and c.fin_id = f.id and c.caja_id = p_caja and o.fecha > p_fecha
                   and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)))))
$$;
revoke execute on function app.caja_fuera_del_general(uuid, uuid, date) from public, anon, authenticated;

-- Las cajas que entran en el cierre propio de una persona: las asignadas a ella (la del delegado la cierra Contabilidad).
create function app.cajas_propias(p_org uuid, p_usuario uuid) returns uuid[]
language sql stable security definer set search_path = ''
as $$
  select coalesce(array_agg(k.id order by k.codigo), '{}') from app.caja_usuario a
  join app.caja k on k.org_id = a.org_id and k.id = a.caja_id
  where a.org_id = p_org and a.user_id = p_usuario and k.tipo <> 'banco'
$$;
revoke execute on function app.cajas_propias(uuid, uuid) from public, anon, authenticated;

-- ¿La caja ya no puede entrar en un precierre de esa fecha? La incluyó un cierre (general o parcial) de esa fecha o posterior, o tiene
-- un pase fechado después: ese dinero todavía está en su saldo de ese día y pasaría dos veces.
create function app.caja_ya_cerrada(p_org uuid, p_caja uuid, p_fecha date) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.cierre_caja c
      join app.precierre_fin f on f.org_id = c.org_id and f.id = c.fin_id and f.tipo = 'cierre'
      join app.precierre p on p.org_id = f.org_id and p.id = f.precierre_id
      where c.org_id = p_org and c.caja_id = p_caja and p.fecha >= p_fecha)
    or exists (select 1 from app.operacion o where o.org_id = p_org and o.caja_id = p_caja and o.origen = 'cierre_pase' and o.fecha > p_fecha
      and o.revierte_a is null and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id))
$$;
revoke execute on function app.caja_ya_cerrada(uuid, uuid, date) from public, anon, authenticated;

-- El precierre abierto en el que está la caja: el parcial que la tiene, o el general si la incluye.
-- En sus propias cajas, la auxiliar cuenta contra un general anterior a hoy solo si no se movieron después: si no, compara con el saldo
-- de hoy. La del delegado sigue en el general.
create function app.precierre_de_caja(p_org uuid, p_caja uuid) returns app.precierre
language sql stable security definer set search_path = ''
as $$
  select p.* from app.precierre p where p.org_id = p_org
    and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id)
    and case when p.parcial then exists (select 1 from app.precierre_saldo s where s.org_id = p.org_id and s.precierre_id = p.id and s.caja_id = p_caja)
             else not app.caja_fuera_del_general(p_org, p_caja, p.fecha)
               and (app.rol_actual() is distinct from 'AUX' or p.fecha >= app.hoy(p_org) or not p_caja = any (app.cajas_propias(p_org, auth.uid()))
                    or not exists (select 1 from app.caja_movimiento m where m.org_id = p_org and m.caja_id = p_caja and m.fecha > p.fecha)) end
  order by p.parcial desc, p.created_at desc limit 1
$$;
revoke execute on function app.precierre_de_caja(uuid, uuid) from public, anon, authenticated;

-- barrera_cierre y precierre_vigente pasan a hablar solo del general.
select pg_temp.parchar_caja('app.barrera_cierre(uuid)', 'f.tipo is distinct from ''reapertura''', 'f.tipo is distinct from ''reapertura'' and not p.parcial');
select pg_temp.parchar_caja('app.precierre_vigente(uuid)', 'where p.org_id = p_org', 'where p.org_id = p_org and not p.parcial');

-- Fecha del pase de un precierre. La de un parcial que se cierra cuando el general ya llegó más adelante pasa al día siguiente del general:
-- nunca escribe en un día que Contabilidad tiene cerrado o en precierre.
create function app.fecha_pase_de(p_org uuid, p_precierre uuid) returns date
language sql stable security definer set search_path = ''
as $$
  select app.fecha_pase(p_org, case when p.parcial then greatest(p.fecha, (select b.fecha from app.barrera_cierre(p_org) b)) else p.fecha end)
  from app.precierre p where p.org_id = p_org and p.id = p_precierre
$$;
revoke execute on function app.fecha_pase_de(uuid, uuid) from public, anon, authenticated;

-- El rechazo para una operación que toca esas cajas: el general (el de siempre) o el de un parcial que tenga alguna.
create function app.rechazo_cierre(p_org uuid, p_fecha date, p_cajas uuid[]) returns text
language sql stable security definer set search_path = ''
as $$
  select coalesce(app.rechazo_cierre(p_org, p_fecha), (
    select case when f.id is not null
        then format('La caja «%s» ya está cerrada hasta el %s (la cerró %s el %s): en ella no entran operaciones con esa fecha ni anteriores. Regístralo con una fecha posterior o en otra caja.',
          k.nombre, to_char(p.fecha, 'DD/MM/YYYY'), q.quien, to_char(f.created_at at time zone o.zona_horaria, 'DD/MM "a las" HH24:MI'))
        else format('La caja «%s» está en precierre del día %s (lo hizo %s el %s): en ella no entran operaciones con esa fecha ni anteriores. La reabre quien lo hizo o Contabilidad, en Cierre del día.',
          k.nombre, to_char(p.fecha, 'DD/MM/YYYY'), q.quien, to_char(p.created_at at time zone o.zona_horaria, 'DD/MM "a las" HH24:MI'))
      end
    from app.precierre p
    join app.precierre_saldo s on s.org_id = p.org_id and s.precierre_id = p.id and s.caja_id = any (p_cajas)
    join app.caja k on k.org_id = s.org_id and k.id = s.caja_id
    join app.org o on o.id = p.org_id
    left join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id
    cross join lateral (select coalesce(app.nombre_de(p_org, coalesce(f.creado_por, p.creado_por)),
                                        (select u.email::text from auth.users u where u.id = coalesce(f.creado_por, p.creado_por)), '—') as quien) q
    where p.org_id = p_org and p.parcial and p.fecha >= p_fecha and f.tipo is distinct from 'reapertura'
    order by p.fecha desc, p.created_at desc limit 1))
$$;
revoke execute on function app.rechazo_cierre(uuid, date, uuid[]) from public, anon, authenticated;

select pg_temp.parchar_caja('app.operacion_cierre()', 'v_msg := app.rechazo_cierre(new.org_id, new.fecha);',
  'v_msg := app.rechazo_cierre(new.org_id, new.fecha, array[new.caja_id, new.caja_destino_id]);');
select pg_temp.parchar_caja('app.operacion_cierre()', 'new.fecha = app.fecha_pase(new.org_id, p.fecha)', 'new.fecha = app.fecha_pase_de(new.org_id, p.id)');

-- La ventana de anulación: cada recibo con el rechazo de sus propias cajas.
select pg_temp.parchar_caja('public.recibos_anulables(uuid,uuid)', 'v_rechazo := app.rechazo_cierre(v_org, v_hoy);', '');
select pg_temp.parchar_caja('public.recibos_anulables(uuid,uuid)', 'as del_banco) x',
  'as del_banco, app.rechazo_cierre(v_org, v_hoy, array[o.caja_id, o.caja_destino_id]) as rechazo) x');
select pg_temp.parchar_caja('public.recibos_anulables(uuid,uuid)', 'v_rechazo is null', 'x.rechazo is null');
select pg_temp.parchar_caja('public.recibos_anulables(uuid,uuid)', 'when v_rechazo is not null and not x.del_banco then v_rechazo',
  'when x.rechazo is not null and not x.del_banco then x.rechazo');
select pg_temp.parchar_caja('public.recibos_anulables(uuid,uuid)', E'\n  v_rechazo text;', '');

-- ============================================================ arqueo: cada caja con su precierre
-- ¿Un conteo posterior de la caja reemplaza a este? No, si este es de un precierre abierto que todavía tiene la caja y el posterior no:
-- el control que hace la auxiliar con la fecha nueva no anula el arqueo que Contabilidad hizo para el general.
create function app.conteo_reemplazado(p_org uuid, p_conteo uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from app.arqueo_conteo c
    join app.arqueo_conteo x on x.org_id = c.org_id and x.caja_id = c.caja_id and x.n > c.n
    where c.org_id = p_org and c.id = p_conteo
      and not (x.precierre_id is distinct from c.precierre_id and exists (select 1 from app.precierre p
        where p.org_id = c.org_id and p.id = c.precierre_id and (p.parcial or not app.caja_fuera_del_general(p_org, c.caja_id, p.fecha))
          and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id))))
$$;
revoke execute on function app.conteo_reemplazado(uuid, uuid) from public, anon, authenticated;
select pg_temp.parchar_caja('app.arqueo_validar()',
  'exists (select 1 from app.arqueo_conteo c where c.org_id = new.org_id and c.caja_id = new.caja_id and c.n > v_c.n)',
  'app.conteo_reemplazado(new.org_id, v_c.id)');
select pg_temp.parchar_caja(f.funcion::regprocedure,
  'exists (select 1 from app.arqueo_conteo x where x.org_id = v_org and x.caja_id = v_c.caja_id and x.n > v_c.n)', 'app.conteo_reemplazado(v_org, v_c.id)')
from unnest(array['public.cerrar_arqueo(uuid,text)', 'public.preparar_ajuste(text,uuid,text,text)', 'public.autorizar_ajuste(uuid)']) f (funcion);
select pg_temp.parchar_caja(f.funcion::regprocedure,
  'exists (select 1 from app.arqueo_conteo x where x.org_id = c.org_id and x.caja_id = c.caja_id and x.n > c.n)', 'app.conteo_reemplazado(c.org_id, c.id)')
from unnest(array['app.operacion_cierre()', 'app.arqueo_conteo_json(uuid,uuid)', 'public.arqueos_anteriores(uuid,integer)', 'public.arqueo_datos(uuid)']) f (funcion);
-- Sin precierre propio (la auxiliar, con un general anterior abierto) no se le ofrece cerrar el conteo de Contabilidad.
select pg_temp.parchar_caja('public.arqueo_datos(uuid)', 'and (v_pre.id is null or c.precierre_id = v_pre.id)',
  'and (v_pre.id is null and not exists (select 1 from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id
      and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id)) or c.precierre_id = v_pre.id)');
select pg_temp.parchar_caja('public.registrar_conteo(text,uuid,jsonb,text,jsonb)', 'v_pre := app.precierre_vigente(v_org);', 'v_pre := app.precierre_de_caja(v_org, p_caja);');
select pg_temp.parchar_caja('public.arqueo_datos(uuid)', 'v_pre := app.precierre_vigente(v_org);', 'v_pre := app.precierre_de_caja(v_org, p_caja);');
select pg_temp.parchar_caja('public.preparar_ajuste(text,uuid,text,text)', 'v_pre := app.precierre_vigente(v_org);', 'v_pre := app.precierre_de_caja(v_org, v_c.caja_id);');
select pg_temp.parchar_caja('public.autorizar_ajuste(uuid)', 'v_pre := app.precierre_vigente(v_org);', 'v_pre := app.precierre_de_caja(v_org, v_c.caja_id);');
select pg_temp.parchar_caja('public.registrar_ajuste(text,uuid,text,text)', 'v_pre := app.precierre_vigente(v_org);', 'v_pre := app.precierre_de_caja(v_org, v_c.caja_id);');
select pg_temp.parchar_caja('app.conteo_pide_motivo(uuid,uuid)', '(app.precierre_vigente(p_org)).id', '(app.precierre_de_caja(p_org, p_caja)).id', 2);
select pg_temp.parchar_caja('app.conteo_superado(uuid,uuid)', '(app.precierre_vigente(p_org)).id', '(app.precierre_de_caja(p_org, c.caja_id)).id');
-- «Desde el último día cerrado» es el de esa caja: un parcial ajeno no acorta la lista de anulaciones.
select pg_temp.parchar_caja('app.arqueo_anulaciones(uuid,uuid)', 'f.tipo = ''cierre''',
  'f.tipo = ''cierre'' and exists (select 1 from app.cierre_caja x where x.org_id = f.org_id and x.fin_id = f.id and x.caja_id = c.caja_id)');

-- ============================================================ cajas y días
create or replace function app.cierre_cajas(p_org uuid, p_fecha date, p_precierre uuid)
returns table (caja_id uuid, codigo text, nombre text, moneda text, saldo numeric, requerida boolean, conteo_id uuid, contado numeric,
               diferencia numeric, sirve boolean, cerrado boolean, destino_id uuid, destino_codigo text, destino_nombre text, importe numeric, posterior numeric)
language sql stable security definer set search_path = ''
as $$
  select k.id, k.codigo, k.nombre, k.moneda, s.saldo,
         k.tipo = 'ingresos' and s.saldo <> 0 or k.tipo = 'ingresos' and exists (select 1 from app.caja_movimiento m join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
             where m.org_id = p_org and m.caja_id = k.id and m.fecha <= p_fecha and m.fecha > coalesce(previo.fecha, '-infinity')
               and o.origen is distinct from 'cierre_pase'),
         c.id, c.contado, c.diferencia,
         c.precierre_id is not distinct from p_precierre and c.id is not null and p_precierre is not null,
         a.id is not null,
         b.id, b.codigo, b.nombre,
         -- Lo contado, sin pasar del saldo según libros HASTA D (puntos 17 y 26).
         case when b.id is not null and c.precierre_id = p_precierre and a.id is not null then greatest(least(c.contado + case when k.tipo = 'ahorro' then least(0, (select coalesce(sum(m.delta), 0)
                from app.caja_movimiento m join app.operacion o on o.org_id = m.org_id and o.id = m.operacion_id
                where m.org_id = p_org and m.caja_id = k.id and m.fecha > p_fecha and o.seq > greatest(c.corte, c.hasta_seq))) else 0 end,
              s.saldo, s.saldo + case when k.tipo = 'ahorro' then
              (select min(t.suma) from (select sum(sum(m.delta)) over (order by m.fecha) as suma from app.caja_movimiento m
                                        where m.org_id = p_org and m.caja_id = k.id and m.fecha > p_fecha group by m.fecha) t) end), 0) else 0 end,
         -- Lo que entró o salió con fecha posterior a D: está en la caja física y no en el saldo de D.
         (select coalesce(sum(m.delta), 0) from app.caja_movimiento m where m.org_id = p_org and m.caja_id = k.id and m.fecha > p_fecha)
  from app.caja k
  -- El último cierre anterior que incluyó ESTA caja, general o parcial.
  cross join lateral (select max(p.fecha) as fecha from app.precierre p
                      join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id and f.tipo = 'cierre'
                      join app.cierre_caja x on x.org_id = f.org_id and x.fin_id = f.id and x.caja_id = k.id
                      where p.org_id = p_org and p.fecha < p_fecha) previo
  cross join lateral (select coalesce(sum(m.delta), 0) as saldo from app.caja_movimiento m
                      where m.org_id = p_org and m.caja_id = k.id and m.fecha <= p_fecha) s
  -- El último conteo de ESTE precierre; si no tiene ninguno, el último de todos.
  left join lateral (select x.* from app.arqueo_conteo x where x.org_id = p_org and x.caja_id = k.id
                     order by coalesce(x.precierre_id = p_precierre, false) desc, x.n desc limit 1) c on true
  left join app.arqueo a on a.org_id = p_org and a.conteo_id = c.id
  left join app.caja b on b.org_id = p_org and b.id = k.destino_id
  where k.org_id = p_org and k.tipo <> 'banco'
    -- Un parcial tiene sus cajas; el general, todas las que no tiene un parcial.
    and case when exists (select 1 from app.precierre p where p.org_id = p_org and p.id = p_precierre and p.parcial)
             then exists (select 1 from app.precierre_saldo x where x.org_id = p_org and x.precierre_id = p_precierre and x.caja_id = k.id)
             -- La auxiliar sin precierre ve sus cajas con su saldo, entren o no en el general.
             else p_precierre is null and app.rol_actual() = 'AUX' or not app.caja_fuera_del_general(p_org, k.id, p_fecha) end
$$;

-- Qué días se pueden precerrar (punto 25). p_cajas null: el general. Con cajas: el parcial, que vale si alguna de ellas todavía no está
-- cerrada para ese día (app.caja_ya_cerrada) y no queda antes de un general abierto.
create function app.fechas_precierre(p_org uuid, p_cajas uuid[]) returns date[]
language sql stable security definer set search_path = ''
as $$
  with a as ( -- las cajas que hoy siguen abiertas (una vez, no por cada operación)
    select array(select c from unnest(p_cajas) c where not app.caja_ya_cerrada(p_org, c, app.hoy(p_org))) as cajas
  ),
  x as (
    select app.hoy(p_org) as hoy,
      (select max(o.fecha) from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id cross join a
        where o.org_id = p_org and o.origen is distinct from 'cierre_pase' and (k.tipo <> 'banco' or o.caja_destino_id is not null)
          and (p_cajas is null or o.caja_id = any (a.cajas) or o.caja_destino_id = any (a.cajas))) as ultima,
      case when p_cajas is null then (select b.fecha from app.barrera_cierre(p_org) b) end as cerrada,
      case when p_cajas is not null then (app.precierre_vigente(p_org)).fecha end as general
  )
  select coalesce(array_agg(f order by f desc), '{}') from x,
    lateral (select x.hoy as f union select x.ultima where x.ultima < x.hoy) d
  where case when p_cajas is null then (x.cerrada is null or f > x.cerrada)
      -- Un pase fechado después de f (el lunes, por un cierre de sábado) no está en el saldo de f: cerrar f lo pasaría dos veces.
      and not exists (select 1 from app.operacion o where o.org_id = p_org and o.origen = 'cierre_pase' and o.fecha > f and o.revierte_a is null
                        and not app.caja_fuera_del_general(p_org, o.caja_id, f)
                        and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id))
    else (x.general is null or f >= x.general)
      and exists (select 1 from unnest(p_cajas) c (id) where not app.caja_ya_cerrada(p_org, c.id, f)) end
$$;
revoke execute on function app.fechas_precierre(uuid, uuid[]) from public, anon, authenticated;
create or replace function app.fechas_precierre(p_org uuid) returns date[]
language sql stable security definer set search_path = ''
as $$ select app.fechas_precierre(p_org, null::uuid[]) $$;

-- ============================================================ precierre y cierre
create or replace function public.precierre_dia(p_clave text, p_fecha date) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_prev app.precierre;
  v_id uuid;
  v_parcial boolean;
  v_cajas uuid[]; -- null en el general
  v_otro record;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX');
  v_parcial := app.rol_actual() = 'AUX'; -- la auxiliar, solo sus cajas
  if p_clave is null or btrim(p_clave) = '' or length(p_clave) > 80 then
    raise exception 'La clave es obligatoria (texto de hasta 80 caracteres).' using errcode = 'P0001';
  end if;
  perform app.bloquear_cierre(v_org);
  select * into v_prev from app.precierre p where p.org_id = v_org and p.clave = p_clave;
  if found then
    if v_prev.fecha is distinct from p_fecha or v_prev.parcial <> v_parcial or v_parcial and v_prev.creado_por is distinct from auth.uid() then
      raise exception 'La clave % ya se usó con otros datos.', p_clave using errcode = 'P0001';
    end if;
    -- Repetir un envío cuyo precierre ya se reabrió no lo rehace: decir «hecho» dejaría el día abierto.
    if exists (select 1 from app.precierre_fin f where f.org_id = v_org and f.precierre_id = v_prev.id and f.tipo = 'reapertura') then
      raise exception 'Ese precierre ya se reabrió: haz el precierre de nuevo.' using errcode = 'P0001';
    end if;
    return public.cierre_estado();
  end if;
  if not v_parcial and (app.precierre_vigente(v_org)).id is not null then
    raise exception 'Ya hay un precierre del día %: ciérralo o reábrelo antes de hacer otro.',
      to_char((app.precierre_vigente(v_org)).fecha, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  if v_parcial then
    perform pg_advisory_xact_lock_shared(hashtextextended('caja_usuario:' || v_org::text, 0)); -- no cambian las cajas a mitad del precierre
    v_cajas := app.cajas_propias(v_org, auth.uid());
    if cardinality(v_cajas) = 0 then
      raise exception 'No tienes una caja asignada: pídela a Contabilidad en Configuración, Cajas.' using errcode = 'P0001';
    end if;
    -- La que ya cerró otra persona (una caja compartida) no vuelve a entrar; las demás sí.
    v_cajas := array(select c from unnest(v_cajas) c where p_fecha is null or not app.caja_ya_cerrada(v_org, c, p_fecha));
    if cardinality(v_cajas) = 0 then
      raise exception 'Tus cajas ya están cerradas con esa fecha: no queda ninguna por precerrar.' using errcode = 'P0001';
    end if;
  end if;
  -- Una caja está en un solo precierre abierto: dos personas que la comparten no la precierran a la vez.
  if v_parcial then
    select p.fecha, p.creado_por, k.nombre as caja,
           coalesce(app.nombre_de(v_org, p.creado_por), (select u.email::text from auth.users u where u.id = p.creado_por)) as quien
      into v_otro
    from app.precierre p
    join app.precierre_saldo s on s.org_id = p.org_id and s.precierre_id = p.id and s.caja_id = any (v_cajas)
    join app.caja k on k.org_id = s.org_id and k.id = s.caja_id
    where p.org_id = v_org and p.parcial and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id)
    order by p.created_at, k.codigo limit 1;
    if found then
      if v_otro.creado_por = auth.uid() then
        raise exception 'Ya hiciste el precierre del día %: ciérralo o reábrelo antes de hacer otro.', to_char(v_otro.fecha, 'DD/MM/YYYY') using errcode = 'P0001';
      end if;
      raise exception '% ya tiene en precierre la caja «%» (día %): pide que lo reabra, o a Contabilidad que lo cierre.', v_otro.quien, v_otro.caja, to_char(v_otro.fecha, 'DD/MM/YYYY') using errcode = 'P0001';
    end if;
  end if;
  if p_fecha is null or not (p_fecha = any (app.fechas_precierre(v_org, case when v_parcial then app.cajas_propias(v_org, auth.uid()) end))) then -- las mismas que ve en pantalla
    raise exception 'Ese día no se puede precerrar: solo hoy, o el último con operaciones si después no hay ninguna.' using errcode = 'P0001';
  end if;
  perform app.bloquear_plan_compartido(v_org);
  perform app.exigir_periodo_abierto(v_org, p_fecha);
  insert into app.precierre (org_id, fecha, clave, parcial) values (v_org, p_fecha, p_clave, v_parcial)
  returning id into v_id;
  if v_parcial then
    insert into app.precierre_saldo (org_id, precierre_id, caja_id, saldo)
    select v_org, v_id, c, coalesce((select sum(m.delta) from app.caja_movimiento m where m.org_id = v_org and m.caja_id = c and m.fecha <= p_fecha), 0)
    from unnest(v_cajas) c;
  else
    insert into app.precierre_saldo (org_id, precierre_id, caja_id, saldo)
    select v_org, v_id, x.caja_id, x.saldo from app.cierre_cajas(v_org, p_fecha, v_id) x;
  end if;
  return public.cierre_estado();
end $$;

select pg_temp.parchar_caja('public.cerrar_dia(text,uuid,jsonb)', 'perform app.exigir_rol(''ADM'', ''CON'');', 'perform app.exigir_rol(''ADM'', ''CON'', ''AUX'');');
-- La auxiliar solo cierra su propio precierre (antes de mirar la clave: tampoco lee el resultado de uno ajeno).
select pg_temp.parchar_caja('public.cerrar_dia(text,uuid,jsonb)', 'perform app.bloquear_cierre(v_org);',
  'perform app.bloquear_cierre(v_org);
  if app.rol_actual() = ''AUX'' and not exists (select 1 from app.precierre p where p.org_id = v_org and p.id = p_precierre and p.parcial and p.creado_por = auth.uid()) then
    raise exception ''Precierre no encontrado.'' using errcode = ''P0002'';
  end if;');
-- Y con las cajas que sigue teniendo asignadas.
select pg_temp.parchar_caja('public.cerrar_dia(text,uuid,jsonb)', 'v_dia := app.fecha_pase(v_org, v_pre.fecha);',
  'if app.rol_actual() = ''AUX'' then
    perform pg_advisory_xact_lock_shared(hashtextextended(''caja_usuario:'' || v_org::text, 0));
    if exists (select 1 from app.precierre_saldo s where s.org_id = v_org and s.precierre_id = p_precierre and not s.caja_id = any (app.cajas_propias(v_org, auth.uid()))) then
      raise exception ''Cambiaron tus cajas desde el precierre: reábrelo y hazlo de nuevo.'' using errcode = ''P0001'';
    end if;
  end if;
  v_dia := app.fecha_pase_de(v_org, p_precierre);');

-- La auxiliar reabre SU precierre mientras no lo haya cerrado (se equivocó o llegó un socio); el motivo queda en la bitácora.
select pg_temp.parchar_caja('public.reabrir_dia(text,uuid,text)', 'perform app.exigir_rol(''ADM'', ''CON'');', 'perform app.exigir_rol(''ADM'', ''CON'', ''AUX'');');
select pg_temp.parchar_caja('public.reabrir_dia(text,uuid,text)', 'perform app.bloquear_cierre(v_org);',
  'perform app.bloquear_cierre(v_org);
  if app.rol_actual() = ''AUX'' and not exists (select 1 from app.precierre p where p.org_id = v_org and p.id = p_precierre and p.parcial and p.creado_por = auth.uid()) then
    raise exception ''Precierre no encontrado.'' using errcode = ''P0002'';
  end if;');

-- ============================================================ lo que ve la pantalla
-- Un precierre abierto, con quién y cuándo.
create function app.precierre_json(p_org uuid, p_id uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', p.id, 'fecha', p.fecha, 'hora', to_char(p.created_at at time zone o.zona_horaria, 'DD/MM HH24:MI'),
    'usuario', coalesce(app.nombre_de(p_org, p.creado_por), (select u.email::text from auth.users u where u.id = p.creado_por)))
  from app.precierre p join app.org o on o.id = p.org_id where p.org_id = p_org and p.id = p_id
$$;
revoke execute on function app.precierre_json(uuid, uuid) from public, anon, authenticated;

-- Un cierre hecho (general o parcial): sus cajas, sus arqueos y sus pases a banco.
create function app.cierre_hecho_json(p_org uuid, p_fin uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('fecha', p.fecha, 'hora', to_char(f.created_at at time zone g.zona_horaria, 'DD/MM HH24:MI'),
    'usuario', coalesce(app.nombre_de(p_org, f.creado_por), (select u.email::text from auth.users u where u.id = f.creado_por)),
    'cajas', coalesce((select jsonb_agg(k.nombre order by k.codigo) from app.cierre_caja cc
        join app.caja k on k.org_id = cc.org_id and k.id = cc.caja_id where cc.org_id = f.org_id and cc.fin_id = f.id), '[]'::jsonb),
    'arqueos', coalesce((select jsonb_agg(cc.conteo_id order by k.codigo) from app.cierre_caja cc
        join app.caja k on k.org_id = cc.org_id and k.id = cc.caja_id
        join app.arqueo a on a.org_id = cc.org_id and a.conteo_id = cc.conteo_id
        where cc.org_id = f.org_id and cc.fin_id = f.id), '[]'::jsonb),
    'sin_arqueo', coalesce((select jsonb_agg(k.nombre order by k.codigo) from app.cierre_caja cc
        join app.caja k on k.org_id = cc.org_id and k.id = cc.caja_id
        where cc.org_id = f.org_id and cc.fin_id = f.id and (cc.saldo_libros <> 0 or cc.conteo_id is not null)
          and not exists (select 1 from app.arqueo a where a.org_id = cc.org_id and a.conteo_id = cc.conteo_id)), '[]'::jsonb),
    'pases', coalesce((select jsonb_agg(jsonb_build_object('caja', k.nombre, 'banco', b.nombre, 'moneda', k.moneda, 'importe', cc.importe,
          'recibo', app.recibo_texto(o.serie, o.numero), 'fecha', o.fecha, 'id', o.id,
          'antes', (select c.fecha from app.operacion c where c.org_id = o.org_id and c.id = case when o.idempotency_key like 'pase:%' then substr(o.idempotency_key, 6)::uuid end),
          'motivo', (select x.motivo from app.operacion x where x.org_id = o.org_id and x.revierte_a = case when o.idempotency_key like 'pase:%' then substr(o.idempotency_key, 6)::uuid end),
          'sugerida', case when app.rechazo_cierre(p_org, o.fecha, array[o.caja_id, o.caja_destino_id]) is null then app.fecha_pase(p_org, o.fecha) end,
          'anulado', exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)) order by k.codigo)
        from app.cierre_caja cc
        join app.caja k on k.org_id = cc.org_id and k.id = cc.caja_id
        join app.operacion o on o.org_id = cc.org_id and o.id = app.pase_actual(cc.org_id, cc.operacion_id)
        join app.caja b on b.org_id = cc.org_id and b.id = cc.destino_id
        where cc.org_id = f.org_id and cc.fin_id = f.id), '[]'::jsonb))
  from app.precierre_fin f
  join app.precierre p on p.org_id = f.org_id and p.id = f.precierre_id
  join app.org g on g.id = f.org_id
  where f.org_id = p_org and f.id = p_fin
$$;
revoke execute on function app.cierre_hecho_json(uuid, uuid) from public, anon, authenticated;

-- La auxiliar recibe solo lo suyo: su precierre, sus cajas y su último cierre.
create or replace function public.cierre_estado() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_org uuid := app.org_actual();
  v_hoy date;
  v_aux boolean;
  v_mias uuid[];
  v_pre app.precierre; -- el de quien mira: el general, o el parcial de la auxiliar
  v_cerrada date;
  v_desde date;
  v_dia date;
  v_bloqueo text;
begin
  perform app.exigir_rol('ADM', 'CON', 'AUX', 'VEN', 'FIS');
  v_hoy := app.hoy(v_org);
  v_aux := app.rol_actual() = 'AUX';
  if v_aux then
    v_mias := app.cajas_propias(v_org, auth.uid());
    select * into v_pre from app.precierre p where p.org_id = v_org and p.parcial and p.creado_por = auth.uid()
      and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id)
    order by p.created_at desc limit 1;
    if v_pre.id is null then
      select format('%s tiene en precierre la caja «%s»: pide que lo reabra, o a Contabilidad que lo cierre.',
          coalesce(app.nombre_de(v_org, p.creado_por), 'Otra persona'), k.nombre) into v_bloqueo
      from app.precierre p
      join app.precierre_saldo s on s.org_id = p.org_id and s.precierre_id = p.id and s.caja_id = any (v_mias)
      join app.caja k on k.org_id = s.org_id and k.id = s.caja_id
      where p.org_id = v_org and p.parcial and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id)
      order by p.created_at limit 1;
    end if;
  else
    v_pre := app.precierre_vigente(v_org);
    select b.fecha into v_cerrada from app.barrera_cierre(v_org) b where b.cerrado;
    -- Punto 22: días anteriores a hoy que quedaron sin cerrar (solo después del primer cierre). Caja por caja, desde el último cierre que
    -- de verdad la incluyó; las que están en un parcial abierto ya salen en «parciales».
    select min(m.fecha) into v_desde from app.caja k
    cross join lateral (select max(p.fecha) as fecha from app.cierre_caja c
        join app.precierre_fin f on f.org_id = c.org_id and f.id = c.fin_id
        join app.precierre p on p.org_id = f.org_id and p.id = f.precierre_id
        where c.org_id = v_org and c.caja_id = k.id) u
    cross join lateral (select min(x.fecha) as fecha from app.caja_movimiento x
        join app.operacion o on o.org_id = x.org_id and o.id = x.operacion_id
        left join app.operacion r on r.org_id = o.org_id and r.id = o.revierte_a
        -- La que nunca entró en uno cuenta desde el primer cierre general.
        where x.org_id = v_org and x.caja_id = k.id and x.fecha < v_hoy
          and x.fecha >= coalesce(u.fecha + 1, (select min(p.fecha) from app.precierre p
                join app.precierre_fin f on f.org_id = p.org_id and f.precierre_id = p.id and f.tipo = 'cierre'
                where p.org_id = v_org and not p.parcial))
          and coalesce(o.origen, r.origen) is distinct from 'cierre_pase') m
    where k.org_id = v_org and k.tipo <> 'banco' and v_cerrada is not null
      and not exists (select 1 from app.precierre p
        join app.precierre_saldo s on s.org_id = p.org_id and s.precierre_id = p.id and s.caja_id = k.id
        where p.org_id = v_org and p.parcial and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id));
  end if;
  v_dia := coalesce(v_pre.fecha, v_hoy);
  return jsonb_build_object(
    'alcance', case when v_aux then 'parcial' else 'general' end,
    'hoy', v_hoy,
    'dia', v_dia,
    'manana', coalesce(app.fecha_pase_de(v_org, v_pre.id), app.fecha_pase(v_org, v_dia)),
    'general', (app.precierre_vigente(v_org)).fecha,
    -- Hasta qué fecha frena el general (abierto o cerrado): reabrir un precierre propio no abre esos días.
    'barrera', (select b.fecha from app.barrera_cierre(v_org) b),
    -- La auxiliar sin día por precerrar porque un pase de sus cajas lleva fecha futura (no porque las haya cerrado hoy).
    'pase_pendiente', case when v_aux then (select case when count(*) > 0 then jsonb_build_object('fecha', min(o.fecha),
          'cajas', string_agg(distinct k.nombre, ', ')) end
        from app.operacion o join app.caja k on k.org_id = o.org_id and k.id = o.caja_id
        where o.org_id = v_org and o.caja_id = any (v_mias) and o.origen = 'cierre_pase' and o.fecha > v_hoy and o.revierte_a is null
          and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id)
          and not exists (select 1 from app.cierre_caja c
            join app.precierre_fin f on f.org_id = c.org_id and f.id = c.fin_id
            join app.precierre p on p.org_id = f.org_id and p.id = f.precierre_id
            where c.org_id = v_org and c.caja_id = o.caja_id and p.fecha >= v_hoy)) end,
    'precierre', case when v_pre.id is not null then app.precierre_json(v_org, v_pre.id) end,
    'bloqueo', v_bloqueo,
    'sin_caja', coalesce(v_aux and cardinality(v_mias) = 0, false),
    'fechas', case when v_pre.id is null and v_bloqueo is null and coalesce(cardinality(v_mias) > 0, true)
                   then to_jsonb(app.fechas_precierre(v_org, v_mias)) else '[]'::jsonb end,
    'sin_cerrar_desde', v_desde,
    'ultimo_cierre', (
      select app.cierre_hecho_json(v_org, f.id) from app.precierre_fin f
      join app.precierre p on p.org_id = f.org_id and p.id = f.precierre_id
      where f.org_id = v_org and f.tipo = 'cierre' and p.parcial = v_aux and (not v_aux or p.creado_por = auth.uid())
      order by p.fecha desc, f.created_at desc limit 1),
    -- Los parciales abiertos, para que Contabilidad los cierre o los reabra.
    'parciales', case when v_aux then '[]'::jsonb else coalesce((
      select jsonb_agg(app.precierre_json(v_org, p.id) || jsonb_build_object('manana', app.fecha_pase_de(v_org, p.id),
          'cajas', coalesce((select jsonb_agg(to_jsonb(x) order by x.codigo) from app.cierre_cajas(v_org, p.fecha, p.id) x), '[]'::jsonb)) order by p.created_at)
      from app.precierre p
      where p.org_id = v_org and p.parcial and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id)), '[]'::jsonb) end,
    -- Y los de cada quien desde el último cierre general: los de esa fecha en adelante y los que se cerraron después de él, aunque sean de
    -- antes (sus arqueos se imprimen y la fecha del pase se puede cambiar).
    'cierres_parciales', case when v_aux then '[]'::jsonb else coalesce((
      select jsonb_agg(app.cierre_hecho_json(v_org, f.id) order by p.fecha desc, f.created_at desc)
      from app.precierre_fin f
      join app.precierre p on p.org_id = f.org_id and p.id = f.precierre_id
      left join lateral (select g.fecha, h.created_at from app.precierre g
            join app.precierre_fin h on h.org_id = g.org_id and h.precierre_id = g.id and h.tipo = 'cierre'
            where g.org_id = v_org and not g.parcial order by g.fecha desc limit 1) u on true
      where f.org_id = v_org and f.tipo = 'cierre' and p.parcial
        and (u.fecha is null or p.fecha >= u.fecha or f.created_at > u.created_at)), '[]'::jsonb) end,
    'cajas', coalesce((select jsonb_agg(to_jsonb(x) order by x.codigo) from app.cierre_cajas(v_org, v_dia, v_pre.id) x
                       where not v_aux or v_pre.id is not null or x.caja_id = any (v_mias)), '[]'::jsonb),
    -- Las cajas que el general de ese día deja fuera porque las tiene un parcial: la pantalla lo dice.
    'fuera', case when v_aux then '[]'::jsonb else coalesce((select jsonb_agg(k.nombre order by k.codigo) from app.caja k
      where k.org_id = v_org and k.tipo <> 'banco' and app.caja_fuera_del_general(v_org, k.id, v_dia)), '[]'::jsonb) end,
    'autoriza_ajustes', app.puede_autorizar_ajuste(),
    -- Diferencias sin regularizar: el último conteo de cada caja, si no cuadró y no tiene ajuste autorizado. Un ajuste anulado
    -- devuelve la suya (la del conteo que ajustó) hasta que la caja se cuente otra vez. Con el día en precierre, si se anuló con
    -- fecha posterior, contar ese día otra vez no lo ve («ciego»): se muestra el último conteo, cuadre o no, hasta cerrar o reabrir.
    'diferencias', coalesce((
      select jsonb_agg(jsonb_build_object('conteo_id', c.id, 'caja_id', k.id, 'caja_nombre', k.nombre, 'moneda', c.moneda, 'diferencia', c.diferencia,
          'fecha', c.fecha, 'dia', (select p.fecha from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id),
          'ajustable', m.razon is null, 'razon', m.razon,
          'ajuste', case when j.id is not null and z.recibo is null then jsonb_build_object('id', j.id, 'motivo', j.motivo, 'respaldo', j.respaldo,
              'preparado_por', (select u.email::text from auth.users u where u.id = j.preparado_por), 'es_mio', j.preparado_por = auth.uid()) end)
        order by k.codigo)
      from app.caja k
      cross join lateral app.precierre_de_caja(k.org_id, k.id) pc
      -- El mismo conteo que usa el cierre: el del precierre abierto de la caja y, si no tiene, el último.
      join lateral (select x.* from app.arqueo_conteo x where x.org_id = k.org_id and x.caja_id = k.id
                    order by coalesce(x.precierre_id = pc.id, false) desc, x.n desc limit 1) u on true
      left join lateral (select y.conteo_id, app.recibo_texto(o.serie, o.numero) as recibo,
            coalesce(o.fecha <= pc.fecha and r.fecha > pc.fecha, false) as ciego
          from app.arqueo_ajuste y
          join app.arqueo_conteo t on t.org_id = y.org_id and t.id = y.conteo_id
          join app.arqueo_ajuste_hecho h on h.org_id = y.org_id and h.ajuste_id = y.id
          join app.operacion o on o.org_id = h.org_id and o.id = h.operacion_id
          join app.operacion r on r.org_id = o.org_id and r.revierte_a = o.id and r.seq > u.hasta_seq
          where y.org_id = k.org_id and t.caja_id = k.id order by ciego desc, r.seq desc limit 1) z on true
      join app.arqueo_conteo c on c.org_id = k.org_id and c.id = case when not z.ciego then z.conteo_id else u.id end
      left join app.arqueo_ajuste j on j.org_id = c.org_id and j.conteo_id = c.id
      cross join lateral (select case
          when z.ciego then format('El ajuste %s se anuló con fecha posterior al %s: cierra o reabre el día y cuenta la caja de nuevo.',
            z.recibo, to_char(pc.fecha, 'DD/MM/YYYY'))
          when z.recibo is not null then format('El ajuste %s se anuló: cuenta de nuevo la caja.', z.recibo)
          when case when pc.id is not null then c.precierre_id is distinct from pc.id
                    else exists (select 1 from app.precierre_fin f where f.org_id = c.org_id and f.precierre_id = c.precierre_id and f.tipo = 'reapertura') end
            then 'Ese conteo ya no sirve: cuenta de nuevo la caja.'
          else app.conteo_superado(c.org_id, c.id) end as razon) m
      where not v_aux and k.org_id = v_org and (c.diferencia <> 0 or z.ciego)
        and (z.recibo is not null or not exists (select 1 from app.arqueo_ajuste_hecho h where h.org_id = v_org and h.ajuste_id = j.id))), '[]'::jsonb));
end $$;

-- ============================================================ fin de mes y resumen
-- Un parcial abierto cuenta como día sin cerrar, igual que el general.
create or replace function app.periodo_sin_adelantar() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v record;
begin
  if new.estado = 'abierto' then
    return new;
  end if;
  if new.fecha_inicio > app.hoy(new.org_id) then
    raise exception 'Ese mes todavía no empezó: no se puede pasar a revisión ni cerrar.' using errcode = 'P0001';
  end if;
  -- Sin el candado «cierre»: el mes ya está bloqueado y se cruzaría con precierre_dia, que al pedir esta fila espera a que se confirme.
  select p.fecha as dia, n.pase, p.parcial, p.creado_por into v
  from app.precierre p cross join lateral (select app.fecha_pase_de(new.org_id, p.id) as pase) n
  where p.org_id = new.org_id and not exists (select 1 from app.precierre_fin f where f.org_id = p.org_id and f.precierre_id = p.id)
    and (p.fecha between new.fecha_inicio and new.fecha_fin or n.pase between new.fecha_inicio and new.fecha_fin)
  order by p.parcial, p.fecha limit 1;
  if found then
    raise exception 'No se puede pasar a revisión ni cerrar este mes: %. Primero cierra % o reábrelo en Cajas y arqueo, Cierre del día.',
      case when v.parcial then format('%s tiene sus cajas en precierre del día %s',
             coalesce(app.nombre_de(new.org_id, v.creado_por), (select u.email::text from auth.users u where u.id = v.creado_por)), to_char(v.dia, 'DD/MM/YYYY'))
           else format('el día %s está en precierre', to_char(v.dia, 'DD/MM/YYYY')) end
      || case when v.dia < new.fecha_inicio then format(' y al cerrarlo el efectivo pasa a banco con fecha %s, de este mes', to_char(v.pase, 'DD/MM/YYYY')) else '' end,
      case when v.parcial then 'ese precierre' else 'ese día' end
      using errcode = 'P0001';
  end if;
  return new;
end $$;

-- El pase de un parcial cerrado tarde salió después del general que había en ese momento: el aviso de feriados parte de ese día.
select pg_temp.parchar_caja('app.aviso_pase(uuid,date[])', 'case when o.id = cc.operacion_id then p.fecha else o.fecha - 1 end',
  'case when o.id <> cc.operacion_id then o.fecha - 1 when not p.parcial then p.fecha else greatest(p.fecha, (select g.fecha from app.precierre g
          where g.org_id = p_org and not g.parcial and g.created_at <= f.created_at and not exists (select 1 from app.precierre_fin x
              where x.org_id = g.org_id and x.precierre_id = g.id and x.tipo = ''reapertura'' and x.created_at <= f.created_at)
          order by g.fecha desc limit 1)) end');

-- Un ajuste de arqueo registrado después del conteo ya pudo corregir ese mismo faltante (el de otro conteo de la caja): se cuenta de
-- nuevo, sea cual sea la fecha del ajuste. El ajuste del propio conteo y los anulados no.
select pg_temp.parchar_caja('app.conteo_superado(uuid,uuid)', $a$r.origen = 'apertura' or r.contingencia)$a$,
  $b$r.origen in ('apertura', 'arqueo_ajuste') or r.contingencia)$b$);
select pg_temp.parchar_caja('app.conteo_superado(uuid,uuid)', $a$(r.origen = 'apertura' or r.fecha <= c.dia)$a$,
  $b$(r.origen in ('apertura', 'arqueo_ajuste') or r.fecha <= c.dia) and not exists (select 1 from app.arqueo_ajuste j
       join app.arqueo_ajuste_hecho h on h.org_id = j.org_id and h.ajuste_id = j.id where j.org_id = c.org_id and j.conteo_id = c.id and h.operacion_id = r.id)$b$);
select pg_temp.parchar_caja('app.conteo_superado(uuid,uuid)', $a$when r.revierte_a is null then format('Después de este conteo entró$a$,
  $b$when r.revierte_a is null and r.origen = 'arqueo_ajuste' then format('Después de este conteo se registró el ajuste %s: cuenta de nuevo la caja.',
        app.recibo_texto(o.serie, o.numero))
      when r.revierte_a is null then format('Después de este conteo entró$b$);

-- «Día cerrado» en el resumen es el cierre general: el de una sola persona no cierra el día.
select pg_temp.parchar_caja('public.resumen_dia(date,date)', 'f.tipo = ''cierre''', 'f.tipo = ''cierre'' and not p.parcial', 2);

drop function pg_temp.parchar_caja(regprocedure, text, text, int);
