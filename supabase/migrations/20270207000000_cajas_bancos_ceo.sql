-- Cuentas de caja y bancos con los códigos y nombres que mandó el CEO el 26-dic-2026 (docs/fuentes/aclaraciones-ceo-2026-12-26.md).
-- Solo se puede mientras el libro está vacío: el plan vuelve a borrador, se corrige y se activa con su misma fecha. Ningún control se desactiva.
-- Donde no está el plan modelo, o ya hay asientos u operaciones, no hace nada.
do $$
declare
  v_plan app.plan_cuentas;
  v_n int;
begin
  for v_plan in
    select p.* from app.plan_cuentas p
    where p.codigo = 'V1-1' and p.vigente_desde is not null
      and not exists (select 1 from app.plan_cuentas q where q.org_id = p.org_id and q.id <> p.id and q.vigente_desde is not null)
      and not exists (select 1 from app.asiento a where a.org_id = p.org_id)
      and not exists (select 1 from app.operacion o where o.org_id = p.org_id)
      and exists (select 1 from app.cuenta c where c.plan_id = p.id and c.codigo = '1110112' and c.nombre = 'Caja de ahorros de socios M/N - Secretaría')
  loop
    perform app.fijar_contexto_auditoria('Cajas y bancos con los códigos del CEO, 26-dic-2026');
    update app.plan_cuentas set vigente_desde = null, activado_por = null where id = v_plan.id;

    update app.cuenta c set nombre = v.nombre, moneda = v.moneda, activa = v.activa
    from (values
      ('1110101', 'Caja general Contadora M/N', 'BOB', true),
      ('1110102', 'Caja general Auxiliar M/N', 'BOB', true),
      ('1110103', 'Caja de ahorros de socios Contadora', 'BOB', true),
      ('1110104', 'Caja de ahorros de socios Auxiliar', 'BOB', true),
      ('1110105', 'Caja especial de ahorros Secretaria', 'BOB', true),
      ('1110106', 'Caja moneda extranjera M/E', 'USD', true),
      ('1110107', 'Efectivo de terceros en custodia', 'BOB', true),
      -- 1110108 (custodia M/E) no cambia. Las que el CEO no nombró pasan a los códigos que quedan libres.
      ('1110109', 'Caja chica Administración', 'BOB', false),
      ('1110110', 'Caja general Delegado M/N', 'BOB', true),
      ('1110111', 'Caja chica Tribunal de Honor', 'BOB', false),
      ('1110112', 'Caja de ahorros de socios M/E', 'USD', false),
      ('1110301', 'Banco cuenta principal M/N', 'BOB', true),
      ('1110302', 'Banco cuenta Otros Ingresos M/N', 'BOB', true),
      ('1110303', 'Bancos y cooperativas M/E', 'USD', false)
    ) v (codigo, nombre, moneda, activa)
    where c.org_id = v_plan.org_id and c.plan_id = v_plan.id and c.codigo = v.codigo;
    get diagnostics v_n = row_count;
    if v_n <> 14 then
      raise exception 'el plan no tiene las 14 cuentas de caja y bancos esperadas (%)', v_n;
    end if;

    -- Ninguna caja puede compartir cuenta con otra (es única): primero se apartan a un código que no existe y después van al suyo.
    update app.caja set cuenta_codigo = '99' || substr(cuenta_codigo, 3)
    where org_id = v_plan.org_id and codigo in ('ING', 'ING-AUX', 'ING-DEL', 'AHO', 'AHO-AUX', 'AHO-SEC');
    update app.caja k set cuenta_codigo = v.cuenta, nombre = v.nombre
    from (values
      ('ING', '1110101', 'Caja general Contadora M/N'),
      ('ING-AUX', '1110102', 'Caja general Auxiliar M/N'),
      ('ING-DEL', '1110110', 'Caja general Delegado M/N'),
      ('AHO', '1110103', 'Caja de ahorros de socios Contadora'),
      ('AHO-AUX', '1110104', 'Caja de ahorros de socios Auxiliar'),
      ('AHO-SEC', '1110105', 'Caja especial de ahorros Secretaria')
    ) v (codigo, cuenta, nombre)
    where k.org_id = v_plan.org_id and k.codigo = v.codigo;

    update app.plan_cuentas set vigente_desde = v_plan.vigente_desde, activado_por = v_plan.activado_por where id = v_plan.id;

    -- Lo que activar_plan y guardar_caja comprueban: cada caja queda en una cuenta que le sirve.
    if exists (select 1 from app.caja k where k.org_id = v_plan.org_id and not app.cuenta_sirve_de_caja(k.org_id, k.cuenta_codigo, k.moneda)) then
      raise exception 'una caja quedó en una cuenta que no le sirve';
    end if;
  end loop;
end $$;

-- «Caja de ingresos» no existe en contabilidad (CEO, 26-dic): los avisos dicen «caja general». Solo cambia el texto.
do $$
declare
  v_f record;
  v_def text;
begin
  for v_f in
    select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('app', 'public') and p.prokind = 'f' and p.prosrc like '%caja de ingresos%'
  loop
    execute replace(pg_get_functiondef(v_f.oid), 'caja de ingresos', 'caja general');
  end loop;
  -- app.caja_de arma el aviso con el tipo de caja: «No tienes una caja de ingresos en bolivianos asignada».
  v_def := pg_get_functiondef('app.caja_de(uuid, text, text)'::regprocedure);
  if strpos(v_def, 'No tienes una caja de % en %') = 0 or strpos(v_def, '      p_tipo, case p_moneda') = 0 then
    raise exception 'app.caja_de cambió: revisar el aviso de la caja';
  end if;
  v_def := replace(v_def, 'No tienes una caja de % en %', 'No tienes una caja % en %');
  execute replace(v_def, '      p_tipo, case p_moneda', '      case p_tipo when ''ingresos'' then ''general'' else ''de '' || p_tipo end, case p_moneda');
end $$;
