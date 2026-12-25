-- FON-01: el asiento del traspaso entre fondos usa una sola cuenta en los dos lados. «Los movimientos entre fondos
-- no generan ingresos adicionales» (contadora, 22-dic-2026, SIS-154): un gasto contra un ingreso subía los dos totales.
drop function public.guardar_cuentas_traspaso_fondo(text, text);

create function public.guardar_cuenta_traspaso_fondo(p_cuenta text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := app.org_actual();
  v_c app.cuenta;
begin
  perform app.exigir_rol('ADM', 'CON');
  perform app.bloquear_plan_compartido(v_org);
  select * into v_c from app.cuenta c where c.org_id = v_org and c.plan_id = app.plan_vigente(v_org, app.hoy(v_org)) and c.codigo = p_cuenta;
  if not found then
    raise exception 'elige la cuenta del traspaso, de la lista' using errcode = 'P0001';
  end if;
  if not v_c.imputable or not v_c.activa or v_c.clase not in ('ingreso', 'gasto') or v_c.moneda <> 'BOB' or v_c.requiere_auxiliar
     or app.cuenta_reservada(v_org, p_cuenta) is not null then
    raise exception 'la cuenta % no sirve para un traspaso entre fondos: tiene que ser de ingreso o gasto, en bolivianos, activa y sin persona', p_cuenta using errcode = 'P0001';
  end if;
  update app.org set traspaso_fondo_debe = p_cuenta, traspaso_fondo_haber = p_cuenta where id = v_org;
end $$;
revoke all on function public.guardar_cuenta_traspaso_fondo(text) from public, anon;
grant execute on function public.guardar_cuenta_traspaso_fondo(text) to authenticated;

-- Quien ya había elegido dos cuentas distintas vuelve a elegir; sus traspasos registrados no cambian.
update app.org set traspaso_fondo_debe = null, traspaso_fondo_haber = null where traspaso_fondo_debe <> traspaso_fondo_haber;
alter table app.org drop constraint org_traspaso_fondo_cuentas,
  add constraint org_traspaso_fondo_cuentas check (traspaso_fondo_debe is not distinct from traspaso_fondo_haber);
