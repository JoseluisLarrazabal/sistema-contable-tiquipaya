-- El asiento de la compra de un activo se podía anular aunque el activo ya tuviera depreciación o baja, y un activo con su compra anulada
-- se seguía depreciando y se daba de baja: el activo salía de una cuenta en la que ya no estaba y la dejaba con saldo contrario.
-- También se podía reclasificar. La compra hecha con «Nuevo activo» ya lo impedía (app.operacion_activo); faltaba la enlazada por su número de asiento.

create function app.activo_frena_anulacion(p_org uuid, p_asiento uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
declare
  v_cod text;
begin
  select a.codigo into v_cod from app.activo_movimiento m join app.activo_fijo a on a.org_id = m.org_id and a.id = m.activo_id
  where m.org_id = p_org and m.asiento_id = p_asiento and m.tipo = 'mejora' and m.anulada_motivo is null limit 1;
  if found then
    raise exception 'Este asiento es una mejora del activo %: anula primero la mejora, en su ficha.', v_cod using errcode = 'P0001';
  end if;
  select a.codigo into v_cod from app.activo_fijo a
  where a.org_id = p_org and a.asiento_id = p_asiento and a.compra_operacion_id is null and a.baja_asiento_id is not null limit 1;
  if found then
    raise exception 'Este asiento es la compra del activo %, que está dado de baja: anula primero la baja, en su ficha.', v_cod using errcode = 'P0001';
  end if;
  select a.codigo into v_cod from app.activo_fijo a
  where a.org_id = p_org and a.asiento_id = p_asiento and a.compra_operacion_id is null and a.estado <> 'baja'
    and (exists (select 1 from app.depreciacion_linea l where l.org_id = p_org and l.activo_id = a.id and l.vivo)
         or exists (select 1 from app.activo_movimiento m where m.org_id = p_org and m.activo_id = a.id and m.anulada_motivo is null)) limit 1;
  if found then
    raise exception 'Este asiento es la compra del activo %, que ya tiene depreciación u otros movimientos: anula antes esos registros, o registra el asiento corregido y anota su número en la ficha del activo.', v_cod using errcode = 'P0001';
  end if;
end $$;
revoke all on function app.activo_frena_anulacion(uuid, uuid) from public, anon, authenticated;

create or replace function app.asiento_mejora() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform app.activo_frena_anulacion(new.org_id, new.revierte_a);
  return new;
end $$;

-- Antes de depreciar, mover o dar de baja: el asiento de la compra tiene que seguir vigente. El candado es el mismo que toma quien lo anula, pero sin
-- esperar: quien llama ya tiene el de los activos, y una anulación con varios recibos los toma en el orden contrario.
create function app.activo_compra_vigente(p_org uuid, p_activos uuid[]) returns void
language plpgsql set search_path = '' as $$
declare
  v_cod text;
begin
  begin
    perform 1 from app.operacion o where o.org_id = p_org and o.id in (
      select s.operacion_id from app.activo_fijo a join app.asiento s on s.org_id = a.org_id and s.id = a.asiento_id
      where a.org_id = p_org and a.id = any (p_activos) and a.compra_operacion_id is null) for share nowait;
    perform 1 from app.asiento s where s.org_id = p_org and s.id in (
      select a.asiento_id from app.activo_fijo a where a.org_id = p_org and a.id = any (p_activos) and a.compra_operacion_id is null) for share nowait;
  exception when lock_not_available then
    raise exception 'Otra persona está anulando o cambiando el comprobante de la compra: espera un momento y vuelve a intentarlo.' using errcode = 'P0001';
  end;
  select string_agg(a.codigo, ', ' order by length(a.codigo), a.codigo) into v_cod
  from app.activo_fijo a join app.asiento s on s.org_id = a.org_id and s.id = a.asiento_id
  where a.org_id = p_org and a.id = any (p_activos) and a.compra_operacion_id is null
    and (exists (select 1 from app.asiento r where r.org_id = p_org and r.revierte_a = s.id)
         or exists (select 1 from app.operacion r where r.org_id = p_org and r.revierte_a = s.operacion_id));
  if v_cod is not null then
    raise exception 'El asiento de la compra está anulado en: %. Escribe en su ficha el número del que vale. Si nunca estuvo en los libros, déjalo vacío y dalo de baja sin asiento.', v_cod using errcode = 'P0001';
  end if;
end $$;
revoke all on function app.activo_compra_vigente(uuid, uuid[]) from public, anon, authenticated;

-- Por aquí sale el costo de un activo de su cuenta, en la baja y en la reclasificación: no sale de donde no está. El número se exige
-- porque el saldo de la cuenta es de todos: sin él, un activo que no está en los libros saldría con el costo de otro.
create or replace function app.activo_salida(p_org uuid, p_activo uuid, p_cuenta text, p_lado text, p_importe numeric) returns jsonb
language plpgsql stable set search_path = '' as $$
declare
  v_sub numeric;   -- lo que hay en la subcuenta del activo
  v_saldo numeric; -- y en toda la cuenta
  v_cod text;
begin
  select coalesce(sum(case when p_lado = 'haber' then l.debe - l.haber else l.haber - l.debe end) filter (where l.activo_id = p_activo), 0),
         coalesce(sum(case when p_lado = 'haber' then l.debe - l.haber else l.haber - l.debe end), 0) into v_sub, v_saldo
  from app.asiento_linea l join app.cuenta c on c.org_id = l.org_id and c.id = l.cuenta_id
  where l.org_id = p_org and c.codigo = p_cuenta;
  if p_lado = 'haber' and p_importe > 0 then
    select a.codigo into v_cod from app.activo_fijo a where a.org_id = p_org and a.id = p_activo and a.asiento_id is null;
    if found then
      raise exception 'Anota en la ficha de % el número del asiento de su compra, o el de los saldos de apertura, antes de sacarlo de su cuenta. Si nunca estuvo en los libros, anula su depreciación si la tiene y dalo de baja sin asiento.', v_cod using errcode = 'P0001';
    end if;
    if v_saldo < p_importe then
      raise exception 'En la cuenta % hay Bs % y el activo costó Bs %: no alcanza. Revisa el costo de la ficha, la cuenta de su categoría y el asiento de su compra.',
        p_cuenta, replace(v_saldo::text, '.', ','), replace(p_importe::text, '.', ',') using errcode = 'P0001';
    end if;
  end if;
  v_sub := least(p_importe, greatest(v_sub, 0));
  return (select coalesce(jsonb_agg(x.l order by x.n), '[]') from (values
    (1, v_sub, jsonb_build_object('cuenta', p_cuenta, p_lado, v_sub, 'activo_id', p_activo)),
    (2, p_importe - v_sub, jsonb_build_object('cuenta', p_cuenta, p_lado, p_importe - v_sub))) x (n, importe, l)
  where x.importe > 0);
end $$;

do $$
declare
  r record;
  v_def text;
begin
  for r in select * from (values
    -- un egreso enlazado por su número: si lo frenara solo el asiento, el recibo quedaría anulado y su asiento, pendiente
    ('app.operacion_activo()', E'  if exists (select 1 from app.activo_fijo a where a.org_id = new.org_id and a.compra_operacion_id = new.revierte_a) then\n',
     E'  perform app.activo_frena_anulacion(new.org_id, (select s.id from app.asiento s where s.org_id = new.org_id and s.operacion_id = new.revierte_a));\n', true),
    ('public.dar_baja_activo(uuid, jsonb)', E'  elsif v_a.costo + v_d.mejoras > 0 then\n',
     E'    perform app.activo_compra_vigente(v_org, array[p_id]);\n', false),
    ('public.registrar_depreciacion(date, numeric)', E'  select jsonb_agg(x.l order by x.lado, x.cuenta, x.fondo, x.activo) into v_lineas from (\n',
     E'  perform app.activo_compra_vigente(v_org, (select array_agg(k.activo_id) from app.depreciacion_calculo(v_org, p_hasta) k));\n', true),
    -- reclasificar, mejora y deterioro
    ('app.activo_para_movimiento(uuid, uuid, date)', E'  perform app.exigir_periodo_abierto(p_org, p_fecha);\n',
     E'  perform app.activo_compra_vigente(p_org, array[p_id]);\n', true),
    ('public.guardar_activo(uuid, jsonb)', E'  -- El asiento de la compra registrada de un activo no es la compra de ningún otro.\n',
     E'  if v_asiento is null and v_viejo.asiento_id is not null\n'
     '     and (exists (select 1 from app.depreciacion_linea l where l.org_id = v_org and l.activo_id = v_id and l.vivo)\n'
     '          or exists (select 1 from app.activo_movimiento m where m.org_id = v_org and m.activo_id = v_id and m.anulada_motivo is null)) then\n'
     '    raise exception ''% ya tiene depreciación u otros movimientos: el asiento de su compra se cambia por otro, no se quita. Si nunca estuvo en los libros, anula antes esos registros.'', v_viejo.codigo using errcode = ''P0001'';\n'
     '  end if;\n', true)
  ) x (fn, ancla, nuevo, antes) loop
    v_def := pg_get_functiondef(r.fn::regprocedure);
    if length(v_def) - length(replace(v_def, r.ancla, '')) <> length(r.ancla) then
      raise exception '% cambió: revisar el ancla', r.fn;
    end if;
    execute replace(v_def, r.ancla, case when r.antes then r.nuevo || r.ancla else r.ancla || r.nuevo end);
  end loop;
end $$;
