-- CAJ-02 (CEO, 23-dic): el pase a banco del cierre se cambia de fecha cuando ese día no se pudo depositar (feriado, bloqueo, banco cerrado).
-- El asiento no se edita: se anula con otro inverso en su misma fecha y se registra el mismo pase con la fecha correcta, enlazados.

create or replace function pg_temp.parchar(p_fn regprocedure, p_antes text, p_despues text, p_veces int default 1) returns void language plpgsql as $$
declare
  v_def text := pg_get_functiondef(p_fn);
begin
  if (length(v_def) - length(replace(v_def, p_antes, ''))) / length(p_antes) <> p_veces then
    raise exception 'parche sin aplicar en %: %', p_fn, left(p_antes, 80);
  end if;
  execute replace(v_def, p_antes, p_despues);
end $$;

-- El pase que hoy vale por uno del cierre: él mismo o, si se cambió de fecha, el último que lo reemplazó.
create function app.pase_actual(p_org uuid, p_id uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  with recursive x as (
    select p_id as id, 0 as n
    union all
    select o.id, x.n + 1 from x join app.operacion o on o.org_id = p_org and o.idempotency_key = 'pase:' || x.id
  )
  select id from x order by n desc limit 1
$$;
revoke all on function app.pase_actual(uuid, uuid) from public, anon, authenticated;

-- La anulación de un pase en su misma fecha es parte del pase: puede ser futura y no cuenta como movimiento de ese día.
select pg_temp.parchar('app.anular_operacion(uuid,date,text,boolean)', 'if p_fecha > app.hoy(v_org) then',
  'if p_fecha > app.hoy(v_org) and not exists (select 1 from app.operacion o where o.org_id = v_org and o.id = p_id and o.origen = ''cierre_pase'' and o.fecha = p_fecha) then');
select pg_temp.parchar('app.anular_operacion(uuid,date,text,boolean)', 'serie, numero, revierte_a, motivo, grupo_id)', 'serie, numero, revierte_a, motivo, grupo_id, origen)');
select pg_temp.parchar('app.anular_operacion(uuid,date,text,boolean)', 'btrim(p_motivo), v_o.grupo_id)',
  'btrim(p_motivo), v_o.grupo_id, case when v_o.origen = ''cierre_pase'' and p_fecha = v_o.fecha then ''cierre_pase'' end)');

select pg_temp.parchar('app.operacion_cierre()', '    if new.revierte_a is not null or not exists (
         select 1 from app.precierre_fin f', '    if new.revierte_a is not null then
      if not exists (select 1 from app.operacion o where o.org_id = new.org_id and o.id = new.revierte_a and o.origen = ''cierre_pase'' and o.fecha = new.fecha) then
        raise exception ''esa anulación no es de un pase a banco'' using errcode = ''P0001'';
      end if;
    -- El mismo pase con otra fecha: solo en la transacción que anuló al anterior.
    elsif new.idempotency_key like ''pase:%'' then
      if not exists (select 1 from app.operacion o join app.operacion x on x.org_id = o.org_id and x.revierte_a = o.id and x.txid = pg_current_xact_id()
                     where o.org_id = new.org_id and ''pase:'' || o.id = new.idempotency_key and o.origen = ''cierre_pase'' and x.fecha = o.fecha
                       and o.caja_id = new.caja_id and o.caja_destino_id = new.caja_destino_id and o.total = new.total) then
        raise exception ''el cambio de fecha no corresponde a un pase recién anulado'' using errcode = ''P0001'';
      end if;
    elsif not exists (
         select 1 from app.precierre_fin f');

-- Un pase anulado ya no espera su fecha: no impide cerrar los días anteriores.
select pg_temp.parchar('app.fechas_precierre(uuid)', 'o.origen = ''cierre_pase'' and o.fecha > f)',
  'o.origen = ''cierre_pase'' and o.fecha > f and o.revierte_a is null
                      and not exists (select 1 from app.operacion x where x.org_id = o.org_id and x.revierte_a = o.id))');

select pg_temp.parchar('public.cierre_estado()', '''recibo'', app.recibo_texto(o.serie, o.numero), ''fecha'', o.fecha,',
  '''recibo'', app.recibo_texto(o.serie, o.numero), ''fecha'', o.fecha, ''id'', o.id,
              ''antes'', (select c.fecha from app.operacion c where c.org_id = o.org_id and c.id = case when o.idempotency_key like ''pase:%'' then substr(o.idempotency_key, 6)::uuid end),
              ''motivo'', (select x.motivo from app.operacion x where x.org_id = o.org_id and x.revierte_a = case when o.idempotency_key like ''pase:%'' then substr(o.idempotency_key, 6)::uuid end),
              ''sugerida'', case when app.rechazo_cierre(v_org, o.fecha) is null then app.fecha_pase(v_org, o.fecha) end,');
select pg_temp.parchar('public.cierre_estado()', 'o.id = cc.operacion_id
            join', 'o.id = app.pase_actual(cc.org_id, cc.operacion_id)
            join');

-- Un feriado nuevo sobre un pase, también si ya se había movido.
select pg_temp.parchar('app.aviso_pase(uuid,date[])', 'o.id = cc.operacion_id', 'o.id = app.pase_actual(cc.org_id, cc.operacion_id)');
select pg_temp.parchar('app.aviso_pase(uuid,date[])', 'app.fecha_pase(p_org, p.fecha) as dia', 'app.fecha_pase(p_org, case when o.id = cc.operacion_id then p.fecha else o.fecha - 1 end) as dia');
select pg_temp.parchar('app.aviso_pase(uuid,date[])', 'Ese pase no se cambia solo: avisa a Contabilidad.', 'Ese pase no se cambia solo: hazlo en Cajas y arqueo, Cierre del día, «Cambiar la fecha».');

-- Al cambiar la fecha de un pase, entre la anulación y el pase nuevo el banco queda sin ese dinero: cambiar_fecha_pase lo comprueba con los dos puestos.
select pg_temp.parchar('app.operacion_saldo()', 'if v_dia is not null then',
  'if v_dia is not null and not coalesce(v_caja = new.caja_destino_id and new.revierte_a::text = current_setting(''app.pase_movido'', true), false) then');

create function public.cambiar_fecha_pase(p_operacion uuid, p_fecha date, p_motivo text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_o app.operacion;
  v_nueva app.operacion;
  v_cierre date;
  v_motivo text;
  v_msg text;
  v_anula uuid;
  v_dia date;
  v_id uuid;
begin
  perform app.exigir_rol('ADM', 'CON');
  v_motivo := app.obl_texto(to_jsonb(p_motivo), 'el motivo', 300, true);
  if length(v_motivo) < 3 then
    raise exception 'Escribe el motivo del cambio de fecha.' using errcode = 'P0001';
  end if;
  if p_fecha is null or not isfinite(p_fecha) then
    raise exception 'Indica la nueva fecha del pase.' using errcode = 'P0001';
  end if;
  perform app.bloquear_cierre(v_org);
  select * into v_o from app.operacion o where o.org_id = v_org and o.id = p_operacion and o.origen = 'cierre_pase' and o.revierte_a is null;
  if not found then
    raise exception 'Pase a banco no encontrado.' using errcode = 'P0002';
  end if;
  -- Un pase se reemplaza una sola vez: repetir el envío no duplica.
  select * into v_nueva from app.operacion o where o.org_id = v_org and o.idempotency_key = 'pase:' || v_o.id;
  if found then
    if v_nueva.fecha <> p_fecha then
      raise exception 'Ese pase ya se cambió al % con el comprobante %. Recarga la página.', to_char(v_nueva.fecha, 'DD/MM/YYYY'),
        app.recibo_texto(v_nueva.serie, v_nueva.numero) using errcode = 'P0001';
    end if;
    return public.cierre_estado();
  end if;
  if p_fecha = v_o.fecha then
    raise exception 'El pase ya lleva esa fecha.' using errcode = 'P0001';
  end if;
  -- El día cerrado del que salió el dinero: antes de él no estaba en la caja.
  select p.fecha into v_cierre from app.cierre_caja cc
  join app.precierre_fin f on f.org_id = cc.org_id and f.id = cc.fin_id
  join app.precierre p on p.org_id = f.org_id and p.id = f.precierre_id
  where cc.org_id = v_org and app.pase_actual(v_org, cc.operacion_id) = v_o.id;
  if p_fecha <= v_cierre then
    raise exception 'El pase va después del día que se cerró (%).', to_char(v_cierre, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  if p_fecha > v_cierre + 30 then
    raise exception 'La nueva fecha queda a más de 30 días del cierre: revisa el mes y el año.' using errcode = 'P0001';
  end if;
  if app.fecha_pase(v_org, p_fecha - 1) <> p_fecha then
    raise exception 'El % el banco no atiende. El siguiente día hábil es el %.', to_char(p_fecha, 'DD/MM/YYYY'),
      to_char(app.fecha_pase(v_org, p_fecha), 'DD/MM/YYYY') using errcode = 'P0001';
  end if;

  perform app.bloquear_plan_compartido(v_org);
  begin
    perform app.exigir_periodo_abierto(v_org, least(p_fecha, v_o.fecha));
    perform app.exigir_periodo_abierto(v_org, greatest(p_fecha, v_o.fecha));
    perform set_config('app.pase_movido', v_o.id::text, true);
    v_anula := app.anular_operacion(v_o.id, v_o.fecha, v_motivo, false);
    perform set_config('app.pase_movido', '', true);
    insert into app.operacion (org_id, fecha, sentido, caja_id, caja_destino_id, moneda, total, importe_destino, tc, serie, numero, idempotency_key, origen)
    values (v_org, p_fecha, v_o.sentido, v_o.caja_id, v_o.caja_destino_id, v_o.moneda, v_o.total, v_o.importe_destino,
            case when v_o.moneda = 'USD' then coalesce((select t.valor from app.tipo_cambio t where t.org_id = v_org and t.fecha = p_fecha), v_o.tc) else v_o.tc end,
            v_o.serie, app.siguiente_numero(v_o.serie, p_fecha), 'pase:' || v_o.id, 'cierre_pase')
    returning id into v_id;
  exception when sqlstate 'P0001' then
    get stacked diagnostics v_msg = message_text;
    if v_msg like 'saldo insuficiente%' then
      raise exception 'No se puede mover el pase: la caja no lo tiene hasta la nueva fecha.' using errcode = 'P0001';
    end if;
    raise exception 'No se puede cambiar la fecha del pase: %', v_msg using errcode = 'P0001';
  end;
  v_dia := app.caja_dia_negativo(v_org, v_o.caja_destino_id, least(v_o.fecha, p_fecha));
  if v_dia is not null then
    raise exception 'No se puede mover el pase al %: el banco ya usó ese dinero el %.', to_char(p_fecha, 'DD/MM/YYYY'), to_char(v_dia, 'DD/MM/YYYY') using errcode = 'P0001';
  end if;
  insert into app.operacion_linea (org_id, operacion_id, n, concepto_id, cantidad, importe)
  select l.org_id, v_id, l.n, l.concepto_id, l.cantidad, l.importe from app.operacion_linea l where l.org_id = v_org and l.operacion_id = v_o.id;
  insert into app.operacion_detalle (org_id, operacion_id, glosa)
  values (v_org, v_id, 'Pase del cierre del día ' || to_char(v_cierre, 'DD/MM/YYYY') || ', antes con fecha ' || to_char(v_o.fecha, 'DD/MM/YYYY') || ' (' || v_motivo || ')');
  insert into app.correccion (org_id, operacion_id, correcta_id) values (v_org, v_o.id, v_id);
  perform app.operacion_verificar_id(v_org, v_id);
  if app.contabilizar_operacion(v_anula) is null or app.contabilizar_operacion(v_id) is null then
    raise exception 'No se puede cambiar la fecha: el pase no se puede contabilizar (%).',
      (select m.motivo from app.operacion_motivo m where m.org_id = v_org and m.operacion_id in (v_anula, v_id) limit 1) using errcode = 'P0001';
  end if;
  return public.cierre_estado();
end $$;
revoke all on function public.cambiar_fecha_pase(uuid, date, text) from public, anon;
grant execute on function public.cambiar_fecha_pase(uuid, date, text) to authenticated;

drop function pg_temp.parchar(regprocedure, text, text, int);
