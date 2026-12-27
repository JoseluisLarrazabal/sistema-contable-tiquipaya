-- El Canastón tardaba más de 8 s con 847 vehículos y la pantalla se cortaba. `canaston_fila` llama a esta función una vez por vehículo,
-- y en lenguaje sql su consulta se planifica de nuevo en cada llamada (unos 5 ms). En plpgsql el plan se guarda. La consulta no cambia.
create or replace function app.multas_pendientes(p_org uuid, p_persona uuid) returns numeric
language plpgsql stable set search_path = ''
as $$
begin
  return (
    select coalesce(sum(s.bs), 0)
    from app.obligacion d cross join lateral app.obligacion_saldo(d.org_id, d.id) s
    where d.org_id = p_org and d.persona_id = p_persona and d.tipo = 'cobrar' and s.bs > 0
      and exists (
        with recursive cadena (id) as (
          select d.id
          union
          select v.obligacion_id from cadena c0 join app.obligacion_movimiento n on n.org_id = d.org_id and n.obligacion_id = c0.id and n.clase = 'origen'
          join app.obligacion_movimiento v on v.org_id = n.org_id and v.asiento_id = n.asiento_id and v.clase = 'aplicacion')
        select 1 from app.obligacion_movimiento m
        join app.asiento_linea al on al.org_id = m.org_id and al.asiento_id = m.asiento_id and al.haber > 0
        join app.cuenta c on c.org_id = al.org_id and c.id = al.cuenta_id
        join app.regla_linea rl on rl.org_id = c.org_id and rl.cuenta_codigo = c.codigo and rl.lado = 'haber'
        join app.regla_contable r on r.org_id = rl.org_id and r.id = rl.regla_id and r.reemplazada_en is null
        join app.concepto k on k.org_id = r.org_id and k.id = r.concepto_id and k.requisito = 'multa'
        where m.org_id = d.org_id and m.obligacion_id in (select c1.id from cadena c1) and m.clase = 'origen'));
end $$;
