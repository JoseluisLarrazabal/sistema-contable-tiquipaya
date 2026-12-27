create or replace function app.arqueo_conteo_json(p_org uuid, p_id uuid)
returns jsonb
language sql
stable security definer
set search_path = ''
as $function$
  select jsonb_build_object(
    'conteo_id', c.id, 'caja_id', k.id, 'caja_codigo', k.codigo, 'caja_nombre', k.nombre, 'moneda', c.moneda,
    'org_nombre', g.nombre, 'fecha', c.fecha, 'hora', to_char(c.created_at at time zone g.zona_horaria, 'HH24:MI'),
    'del_delegado', exists (select 1 from app.caja_usuario a join app.usuario_rol r on r.org_id = a.org_id and r.user_id = a.user_id
        where a.org_id = c.org_id and a.caja_id = c.caja_id and r.activo and r.rol = 'VEN'),
    'usuario', (select coalesce(nullif(u.raw_user_meta_data->>'nombre', ''), u.email::text) from auth.users u where u.id = c.creado_por),
    'cortes', c.detalle, 'contado', c.contado, 'esperado', c.esperado, 'diferencia', c.diferencia, 'saldo_inicial', c.saldo_inicial,
    'usuarios', app.arqueo_usuarios(c.org_id, c.id),
    'dia', (select p.fecha from app.precierre p where p.org_id = c.org_id and p.id = c.precierre_id),
    'motivo', c.motivo,
    'anulaciones', app.arqueo_anulaciones(c.org_id, c.id),
    'ajuste', (select jsonb_build_object('motivo', j.motivo, 'respaldo', j.respaldo,
        'preparado_por', (select coalesce(nullif(u.raw_user_meta_data->>'nombre', ''), u.email::text) from auth.users u where u.id = j.preparado_por),
        'autorizado_por', (select coalesce(nullif(u.raw_user_meta_data->>'nombre', ''), u.email::text) from auth.users u where u.id = h.autorizado_por),
        'recibo', (select app.recibo_texto(o.serie, o.numero) from app.operacion o where o.org_id = h.org_id and o.id = h.operacion_id),
        'anulado', exists (select 1 from app.operacion r where r.org_id = h.org_id and r.revierte_a = h.operacion_id))
      from app.arqueo_ajuste j left join app.arqueo_ajuste_hecho h on h.org_id = j.org_id and h.ajuste_id = j.id
      where j.org_id = c.org_id and j.conteo_id = c.id),
    'estado', case when a.id is not null then 'cerrado'
                   when exists (select 1 from app.arqueo_conteo x where x.org_id = c.org_id and x.caja_id = c.caja_id and x.n > c.n) then 'recontado'
                   else 'pendiente' end,
    'cierre', case when a.id is not null then jsonb_build_object('justificacion', a.justificacion, 'cerrado_por',
        (select coalesce(nullif(u.raw_user_meta_data->>'nombre', ''), u.email::text) from auth.users u where u.id = a.cerrado_por),
        'fecha', (a.created_at at time zone g.zona_horaria)::date, 'hora', to_char(a.created_at at time zone g.zona_horaria, 'HH24:MI')) end)
  from app.arqueo_conteo c
  join app.caja k on k.org_id = c.org_id and k.id = c.caja_id
  join app.org g on g.id = c.org_id
  left join app.arqueo a on a.org_id = c.org_id and a.conteo_id = c.id
  where c.org_id = p_org and c.id = p_id
$function$;
