-- Datos ficticios para probar la interfaz en local: `pnpm db:demo`. Nombres inventados; no es parte del seed.
-- Contraseña de los seis usuarios (aux@, con@, adm@, ven@, sec@ y fis@smtt.example): Demo-smtt-2026
-- Una sola sentencia: `supabase db query` no admite varias.
do $$
declare
  v_org uuid := (select id from app.org where nombre = 'SMTT (desarrollo)');
  v_hoy date;
  v_lunes date;
  v_plan uuid;
  v_anio int;
  v_prev date[];
  v_veh uuid;
  v_veh2 uuid;
  v_veh3 uuid;
  v_nuevo boolean;
  v_j jsonb;
begin
  -- Guarda: solo corre donde todo usuario existente es de demostración (nunca sobre datos reales).
  -- ssl = off solo en el Postgres local de Supabase; los proyectos alojados lo tienen encendido.
  if current_setting('ssl') <> 'off' then
    raise exception 'demo.sql solo corre en la base local (ssl encendido: parece una base remota)';
  end if;
  if not exists (select 1 from app.org where nombre = 'SMTT (desarrollo)')
     or exists (select 1 from auth.users where coalesce(email, '') not like '%@smtt.example') then
    raise exception 'demo.sql solo corre en la base local de desarrollo';
  end if;

  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change)
select '00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated', u.email,
  extensions.crypt('Demo-smtt-2026', extensions.gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', ''
from (values
  ('00000000-0000-4000-8000-0000000000a1'::uuid, 'aux@smtt.example'),
  ('00000000-0000-4000-8000-0000000000c1'::uuid, 'con@smtt.example'),
  ('00000000-0000-4000-8000-0000000000d1'::uuid, 'adm@smtt.example'),
  ('00000000-0000-4000-8000-0000000000e1'::uuid, 'ven@smtt.example'),
  ('00000000-0000-4000-8000-0000000000f1'::uuid, 'sec@smtt.example'),
  ('00000000-0000-4000-8000-0000000000b1'::uuid, 'fis@smtt.example')) u (id, email)
on conflict (id) do nothing;

  insert into auth.identities (id, user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
select u.id, u.id, u.id::text, 'email',
  jsonb_build_object('sub', u.id::text, 'email', u.email, 'email_verified', true), now(), now(), now()
from auth.users u
where u.email like '%@smtt.example'
on conflict do nothing;

  insert into app.usuario_rol (org_id, user_id, rol)
select o.id, m.id, m.rol::app.rol
from app.org o,
  (values ('00000000-0000-4000-8000-0000000000a1'::uuid, 'AUX'), ('00000000-0000-4000-8000-0000000000c1'::uuid, 'CON'),
          ('00000000-0000-4000-8000-0000000000d1'::uuid, 'ADM'), ('00000000-0000-4000-8000-0000000000e1'::uuid, 'VEN'),
          ('00000000-0000-4000-8000-0000000000f1'::uuid, 'SEC'), ('00000000-0000-4000-8000-0000000000b1'::uuid, 'FIS')) m (id, rol)
where o.nombre = 'SMTT (desarrollo)'
  and not exists (select 1 from app.usuario_rol ur where ur.user_id = m.id and ur.activo);

  -- Varios bloques agregan cuentas con el plan ya activo: eso pide el permiso que en la pantalla da la contraseña.
  perform public.otorgar_permiso_plan('00000000-0000-4000-8000-0000000000d1');
  if exists (select 1 from app.persona where org_id = v_org and codigo like 'DEMO-%') then
    raise notice 'los datos de demostración ya existen';
  else

  insert into app.linea (org_id, codigo, nombre) values (v_org, 'L101', '101'), (v_org, 'L103', '103'), (v_org, 'L120', '120');

  -- es_cliente cubre a quien no tiene afiliación ni vehículo; el resto aparece a AUX por afiliación o titularidad.
  insert into app.persona (org_id, codigo, nombre, documento, tipo, es_cliente) values
    (v_org, 'DEMO-01', 'Juan Mamani Quispe', '4418203', 'natural', true),
    (v_org, 'DEMO-02', 'Juan Mamani Quispe', '7703156', 'natural', true),
    (v_org, 'DEMO-03', 'Rosario Colque Flores', '6120945', 'natural', true),
    (v_org, 'DEMO-04', 'Edwin Choque Villca', '8854127', 'natural', true),
    (v_org, 'DEMO-05', 'Marcelina Condori Apaza', '3320671', 'natural', true),
    (v_org, 'DEMO-06', 'Pedro Limachi Gutiérrez', '5127740', 'natural', true),
    (v_org, 'DEMO-07', 'Lucio Mendoza Tito', '9012345', 'natural', true),
    (v_org, 'DEMO-08', 'Fabiola Ramos Yujra', '6655443', 'natural', true);

  insert into app.vehiculo (org_id, codigo, linea_id, modalidad, baja_fecha)
  select v_org, x.cod, l.id, 'hoja_ruta', x.baja
  from (values
    ('DEMO-V1', 'L101', null::date), ('DEMO-V2', 'L103', null), ('DEMO-V3', 'L120', null), ('DEMO-V4', 'L101', null),
    ('DEMO-V5', 'L103', null), ('DEMO-V6', 'L120', date '2025-06-30'), ('DEMO-V7', 'L101', null), ('DEMO-V8', 'L103', null)
  ) x (cod, lin, baja)
  join app.linea l on l.org_id = v_org and l.codigo = x.lin;

  -- V5 cambió de placa: 1180 ABC fue la anterior (coincidencia por placa histórica).
  insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde, vigente_hasta)
  select v_org, ve.id, x.placa, x.desde, x.hasta
  from (values
    ('DEMO-V1', '4821KTR', date '2019-03-01', null::date), ('DEMO-V2', '2290BPD', date '2018-05-10', null),
    ('DEMO-V3', '3377HNM', date '2017-01-15', null), ('DEMO-V4', '1904XCV', date '2020-08-01', null),
    ('DEMO-V5', '1180ABC', date '2016-02-01', date '2022-03-31'), ('DEMO-V5', '5562LKD', date '2022-04-01', null),
    ('DEMO-V6', '4096TSR', date '2015-07-01', null), ('DEMO-V7', '6650MNP', date '2021-11-20', null),
    ('DEMO-V8', '7718RTS', date '2022-09-05', null)
  ) x (cod, placa, desde, hasta)
  join app.vehiculo ve on ve.org_id = v_org and ve.codigo = x.cod;

  -- Rosario (DEMO-03) titular de V3 y V4; Marcelina (DEMO-05) fue titular de V6, que está de baja.
  insert into app.titularidad (org_id, persona_id, vehiculo_id, vigente_desde, vigente_hasta)
  select v_org, pe.id, ve.id, x.desde, x.hasta
  from (values
    ('DEMO-01', 'DEMO-V1', date '2019-03-01', null::date), ('DEMO-02', 'DEMO-V2', date '2018-05-10', null),
    ('DEMO-03', 'DEMO-V3', date '2017-01-15', null), ('DEMO-03', 'DEMO-V4', date '2020-08-01', null),
    ('DEMO-04', 'DEMO-V5', date '2016-02-01', null), ('DEMO-05', 'DEMO-V6', date '2015-07-01', date '2025-06-30'),
    ('DEMO-07', 'DEMO-V7', date '2021-11-20', null), ('DEMO-08', 'DEMO-V8', date '2022-09-05', null)
  ) x (per, veh, desde, hasta)
  join app.persona pe on pe.org_id = v_org and pe.codigo = x.per
  join app.vehiculo ve on ve.org_id = v_org and ve.codigo = x.veh;

  -- Pedro (DEMO-06) es socio sin vehículo.
  insert into app.afiliacion (org_id, persona_id, linea_id, vigente_desde)
  select v_org, pe.id, l.id, date '2020-01-01'
  from app.persona pe join app.linea l on l.org_id = v_org and l.codigo = 'L101'
  where pe.org_id = v_org and pe.codigo in ('DEMO-01', 'DEMO-06');
  end if;

  -- Catálogo y cobros de ventanilla (AUX-01), con las RPC del sistema como ADM; la hoja se cobra como AUX.
  v_nuevo := not exists (select 1 from app.concepto where org_id = v_org and uso = 'hoja');
  if not v_nuevo then
    raise notice 'el catálogo de ventanilla ya existe';
  end if;
  v_hoy := app.hoy(v_org);
  v_anio := extract(year from v_hoy)::int; -- gestión del plan, la tarifa y las reglas: desde el 1 de enero del año en curso
  if v_nuevo then
  -- La semana que se cobra «hoy»: la penúltima cobrable (la actual; el 25 al 31-dic-2028, sin semana actual, la 52 de la gestión que terminó).
  select s.lunes into v_lunes from app.semanas_cobrables(v_org, v_hoy) s order by s.lunes desc offset 1 limit 1;
  select id into v_veh from app.vehiculo where org_id = v_org and codigo = 'DEMO-V1';
  select id into v_veh2 from app.vehiculo where org_id = v_org and codigo = 'DEMO-V7';
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
  set local role authenticated;

  -- La gestión en curso y la siguiente (la semana siguiente a la actual puede caer en la próxima).
  if not exists (select 1 from app.gestion where org_id = v_org and anio = v_anio) then perform public.abrir_gestion(v_anio); end if;
  if not exists (select 1 from app.gestion where org_id = v_org and anio = v_anio + 1) then perform public.abrir_gestion(v_anio + 1); end if;

  v_plan := public.crear_plan('demo', 'Plan de cuentas de demostración');
  perform public.guardar_cuenta(v_plan, c.cod, c.nom, c.nat, c.clase, c.imp, c.aux, 'BOB', null)
  from (values
    ('1', 'Activo', 'deudora', 'activo', false, false),
    ('11', 'Caja de ingresos Bs', 'deudora', 'activo', true, false),
    ('12', 'Caja de ahorro Bs', 'deudora', 'activo', true, false),
    ('2', 'Pasivo', 'acreedora', 'pasivo', false, false),
    ('21', 'Ahorro de afiliados', 'acreedora', 'pasivo', true, true),
    ('26', 'Garantías recibidas', 'acreedora', 'pasivo', true, false),
    ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, false),
    ('31', 'Capital y deudas anteriores al sistema', 'acreedora', 'patrimonio', true, false),
    ('4', 'Ingresos', 'acreedora', 'ingreso', false, false),
    ('40', 'Ingresos por servicios', 'acreedora', 'ingreso', false, false),
    ('401', 'Ingreso por frecuencias', 'acreedora', 'ingreso', true, false),
    ('402', 'Afiliaciones', 'acreedora', 'ingreso', true, false),
    ('403', 'Alquileres y otros servicios', 'acreedora', 'ingreso', true, false),
    ('41', 'Ingreso por hojas de ruta', 'acreedora', 'ingreso', true, false),
    ('43', 'Multas', 'acreedora', 'ingreso', true, false),
    ('45', 'Cuotas sindicales', 'acreedora', 'ingreso', true, false),
    ('49', 'Aportes Pro-Canastón', 'acreedora', 'ingreso', true, false),
    ('5', 'Gastos', 'deudora', 'gasto', false, false),
    ('51', 'Gastos de oficina', 'deudora', 'gasto', true, false),
    ('52', 'Gastos de servicios', 'deudora', 'gasto', true, false)) c (cod, nom, nat, clase, imp, aux);
  perform public.activar_plan(v_plan, make_date(v_anio, 1, 1));

  perform public.configurar_serie('HR', 'Hojas de ruta', 0);
  perform public.configurar_serie('AH', 'Ahorro', 0);
  perform public.configurar_serie('EG', 'Egresos', 0);
  perform public.guardar_caja('ING', 'Caja de ingresos Bs', 'ingresos', 'BOB', '11');
  perform public.guardar_caja('AHO', 'Caja de ahorro Bs', 'ahorro', 'BOB', '12');
  perform public.guardar_concepto('HOJA', 'Hoja de ruta', 'ingreso_restringido', 'HR', null, false, true, false, '{ADM,CON,AUX}');
  perform public.guardar_concepto('AHORRO', 'Ahorro', 'ahorro', 'AH', null, true, true, true, '{ADM,CON}');
  perform public.guardar_concepto('MATERIAL', 'Material de escritorio', 'egreso', 'EG', null, false, true);
  perform public.guardar_concepto('LIMPIEZA', 'Servicio de limpieza', 'egreso', 'EG', null, false, true);
  -- Solo CON guarda tarifas.
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
  perform public.guardar_tarifa('HOJA', make_date(v_anio, 1, 1), 90);
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
  perform public.fijar_uso_concepto('hoja', 'HOJA');
  perform public.fijar_uso_concepto('ahorro', 'AHORRO');
  -- Fondos genéricos (si no existen) y reparto de la hoja: 57 + 18 + 3 + 6 + 6 = 90, la tarifa ficticia (CC-01).
  -- Con códigos propios de la demo: no chocan con fondos que alguien creó desde la pantalla.
  perform public.guardar_centro_costo(f.c, f.n, make_date(v_anio, 1, 1))
  from (values ('DEMO-ADM', 'Administración'), ('DEMO-PCA', 'Pro-Canastón'), ('DEMO-PDE', 'Pro-Deporte'), ('DEMO-PFE', 'Pro-Festividad'), ('DEMO-FAS', 'FAS')) f (c, n)
  where not exists (select 1 from app.centro_costo c where c.org_id = v_org and c.codigo = f.c);
  perform public.guardar_regla('HOJA', 'entrada', null, make_date(v_anio, 1, 1),
    '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"41","importe":"total","fondos":[{"fondo":"DEMO-ADM","importe":57},{"fondo":"DEMO-PCA","importe":18},{"fondo":"DEMO-PDE","importe":3},{"fondo":"DEMO-PFE","importe":6},{"fondo":"DEMO-FAS","importe":6}]}]');
  perform public.guardar_regla('AHORRO', 'entrada', null, make_date(v_anio, 1, 1),
    '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"21","importe":"total","persona":true}]');
  perform public.guardar_regla('AHORRO', 'salida', null, make_date(v_anio, 1, 1),
    '[{"lado":"debe","cuenta":"21","importe":"total","persona":true},{"lado":"haber","caja":"origen","importe":"total"}]');
  perform public.guardar_regla('MATERIAL', 'salida', null, make_date(v_anio, 1, 1),
    '[{"lado":"debe","cuenta":"51","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');
  perform public.guardar_regla('LIMPIEZA', 'salida', null, make_date(v_anio, 1, 1),
    '[{"lado":"debe","cuenta":"52","importe":"total"},{"lado":"haber","caja":"origen","importe":"total"}]');

  end if;

  -- KAR-03 y AUX-02: nivelación y frecuencias. Va antes de los cobros de abajo, que ya dependen de las hojas previas.
  -- DEMO-V2 queda con faltante en tres gestiones, cada una a su precio (40 hojas previas), y DEMO-V3 sin previas (anterior al sistema: no se le piden); el radiomóvil
  -- DEMO-V9 al día, la volqueta DEMO-V10 con dos gestiones sin pagar y la camioneta DEMO-V11 con 40 semanas de la gestión actual; los demás están al
  -- día. Radiomóvil, volqueta y camioneta sin cobros.
  if exists (select 1 from app.concepto where org_id = v_org and uso = 'nivelacion') then
    raise notice 'el catálogo de nivelación y frecuencias ya existe';
  else
    reset role;
    insert into app.vehiculo (org_id, codigo, linea_id, modalidad)
    select v_org, x.cod, l.id, x.modalidad
    from (values ('DEMO-V9', 'L120', 'radio_movil'), ('DEMO-V10', 'L101', 'volqueta'), ('DEMO-V11', 'L103', 'camioneta')) x (cod, lin, modalidad)
    join app.linea l on l.org_id = v_org and l.codigo = x.lin
    where not exists (select 1 from app.vehiculo e where e.org_id = v_org and e.codigo = x.cod);
    insert into app.vehiculo_placa (org_id, vehiculo_id, placa, vigente_desde)
    select v_org, ve.id, x.placa, x.desde
    from (values ('DEMO-V9', '8801RDM', date '2021-03-01'), ('DEMO-V10', '9902VQT', date '2020-06-01'), ('DEMO-V11', '3105CMT', date '2021-07-01')) x (cod, placa, desde)
    join app.vehiculo ve on ve.org_id = v_org and ve.codigo = x.cod;
    insert into app.titularidad (org_id, persona_id, vehiculo_id, vigente_desde)
    select v_org, pe.id, ve.id, x.desde
    from (values ('DEMO-06', 'DEMO-V9', date '2021-03-01'), ('DEMO-05', 'DEMO-V10', date '2020-06-01'), ('DEMO-08', 'DEMO-V11', date '2021-07-01')) x (per, veh, desde)
    join app.persona pe on pe.org_id = v_org and pe.codigo = x.per
    join app.vehiculo ve on ve.org_id = v_org and ve.codigo = x.veh;
    -- Hojas previas de la gestión anterior y de la actual: así se puede cobrar cualquier día del año, incluido el 28-dic (la primera hoja de la gestión siguiente).
    insert into app.hoja_previa (org_id, vehiculo_id, gestion, hojas, exento, motivo)
    select v_org, ve.id, v_anio + x.d, x.hojas, x.exento, x.motivo
    from (values
      ('DEMO-V1', -1, 52, false, 'Demo: hojas del sistema anterior'),
      ('DEMO-V1', 0, 0, true, 'Demo: cargado del sistema anterior'),
      ('DEMO-V4', -1, 52, false, 'Demo: hojas del sistema anterior'),
      ('DEMO-V4', 0, 0, true, 'Demo: cargado del sistema anterior'),
      ('DEMO-V5', -1, 52, false, 'Demo: hojas del sistema anterior'),
      ('DEMO-V5', 0, 0, true, 'Demo: cargado del sistema anterior'),
      ('DEMO-V7', -1, 52, false, 'Demo: hojas del sistema anterior'),
      ('DEMO-V7', 0, 0, true, 'Demo: cargado del sistema anterior'),
      ('DEMO-V8', -1, 52, false, 'Demo: hojas del sistema anterior'),
      ('DEMO-V8', 0, 0, true, 'Demo: cargado del sistema anterior'),
      ('DEMO-V2', -3, 40, false, 'Demo: le faltan hojas por nivelar'),
      ('DEMO-V2', -2, 40, false, 'Demo: le faltan hojas por nivelar'),
      ('DEMO-V2', -1, 40, false, 'Demo: le faltan hojas por nivelar'),
      ('DEMO-V2', 0, 40, false, 'Demo: le faltan hojas por nivelar'),
      ('DEMO-V9', -1, 52, false, 'Demo: semanas del sistema anterior'),
      ('DEMO-V9', 0, 0, true, 'Demo: cargado del sistema anterior'),
      ('DEMO-V10', -2, 0, false, 'Demo: gestión sin pagar'),
      ('DEMO-V10', -1, 0, false, 'Demo: gestión sin pagar'),
      ('DEMO-V10', 0, 52, false, 'Demo: pagada en el sistema anterior'),
      ('DEMO-V11', -1, 52, false, 'Demo: semanas del sistema anterior'),
      ('DEMO-V11', 0, 40, false, 'Demo: le faltan semanas de la gestión actual')) x (cod, d, hojas, exento, motivo)
    join app.vehiculo ve on ve.org_id = v_org and ve.codigo = x.cod
    on conflict do nothing;
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
    set local role authenticated;
    perform public.configurar_serie('NV', 'Nivelación de hojas', 0);
    perform public.configurar_serie('FR', 'Frecuencias', 0);
    perform public.guardar_concepto('NIVEL', 'Nivelación de hojas', 'ingreso_restringido', 'NV', null, false, true, false, '{ADM,CON,AUX}');
    perform public.guardar_concepto('FRSEM', 'Frecuencia semanal', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
    perform public.guardar_concepto('FRCAM', 'Frecuencia de camionetas', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
    perform public.guardar_concepto('FRANU', 'Frecuencia anual de volquetas', 'ingreso_restringido', 'FR', null, false, true, false, '{ADM,CON,AUX}');
    -- Solo CON guarda tarifas.
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
    perform public.guardar_tarifa('NIVEL', make_date(v_anio - 3, 1, 1), 60); -- importes ficticios: cada gestión se nivela a su precio
    perform public.guardar_tarifa('NIVEL', make_date(v_anio - 2, 1, 1), 70, true);
    perform public.guardar_tarifa('NIVEL', make_date(v_anio - 1, 1, 1), 80, true);
    perform public.guardar_tarifa('NIVEL', make_date(v_anio, 1, 1), 90, true);
    perform public.guardar_tarifa('FRSEM', make_date(v_anio, 1, 1), 54);
    perform public.guardar_tarifa('FRCAM', make_date(v_anio, 1, 1), 70);
    perform public.guardar_tarifa('FRANU', make_date(v_anio - 2, 1, 1), 500); -- importes ficticios
    perform public.guardar_tarifa('FRANU', make_date(v_anio - 1, 1, 1), 600, true);
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
    perform public.fijar_uso_concepto('nivelacion', 'NIVEL');
    perform public.fijar_uso_concepto('frecuencia_semanal', 'FRSEM');
    perform public.fijar_uso_concepto('frecuencia_camioneta', 'FRCAM');
    perform public.fijar_uso_concepto('frecuencia_anual', 'FRANU');
    perform public.guardar_regla(c.cod, 'entrada', null, make_date(v_anio, 1, 1),
      jsonb_build_array(jsonb_build_object('lado', 'debe', 'caja', 'origen', 'importe', 'total'), jsonb_build_object('lado', 'haber', 'cuenta', c.cta, 'importe', 'total')))
    from (values ('NIVEL', '41'), ('FRSEM', '401'), ('FRCAM', '401'), ('FRANU', '401')) c (cod, cta);
    reset role;
  end if;

  -- OPE-01 y AUX-03: otros ingresos y reposición. Cinco conceptos ficticios, cada uno en su cuenta.
  if exists (select 1 from app.concepto where org_id = v_org and codigo = 'REPO') then
    raise notice 'el catálogo de otros ingresos ya existe';
  else
    select id into v_veh3 from app.vehiculo where org_id = v_org and codigo = 'DEMO-V4';
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
    set local role authenticated;
    perform public.configurar_serie('IN', 'Otros ingresos', 0);
    perform public.configurar_serie('MV', 'Reposiciones y varios', 0);
    perform public.guardar_concepto('AFILIA', 'Afiliación de socio', 'ingreso_restringido', 'IN', null, false, true, false, '{ADM,CON,AUX}');
    perform public.guardar_concepto('REPO', 'Reposición de hoja de ruta', 'ingreso_restringido', 'MV', null, false, true, false, '{ADM,CON,AUX}');
    perform public.guardar_concepto('10016', 'Reposición de material', 'ingreso_libre', 'MV', null, false, true, true, '{ADM,CON,AUX}'); -- «Vender material» lo busca por este código
    perform public.guardar_concepto('ALQUILER', 'Alquiler del salón', 'ingreso_libre', 'IN', null, false, true);
    perform public.guardar_concepto('GARANTIA', 'Garantía de herramienta', 'garantia', 'IN', null, true, true);
    perform public.guardar_concepto('SALDOINI', 'Saldo inicial de caja', 'aporte_patrimonial', 'IN', null, false, true);
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true); -- las tarifas las guarda CON
    perform public.guardar_tarifa('AFILIA', make_date(v_anio, 1, 1), 150); -- importes ficticios
    perform public.guardar_tarifa('REPO', make_date(v_anio, 1, 1), 25);
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
    perform public.guardar_regla(c.cod, 'entrada', null, make_date(v_anio, 1, 1),
      jsonb_build_array(jsonb_build_object('lado', 'debe', 'caja', 'origen', 'importe', 'total'), jsonb_build_object('lado', 'haber', 'cuenta', c.cta, 'importe', 'total')))
    from (values ('AFILIA', '402'), ('REPO', '403'), ('10016', '403'), ('ALQUILER', '403'), ('GARANTIA', '26'), ('SALDOINI', '31')) c (cod, cta);
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
    perform public.registrar_ingreso('demo-ingreso-0001', jsonb_build_object('concepto', 'ALQUILER', 'importe', 200, 'fondo', null,
      'pagador', 'Club Deportivo (ficticio)', 'glosa', 'Alquiler del salón para una reunión', 'respaldo', 'Recibo 001 (ficticio)'));
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000a1","role":"authenticated"}', true);
    perform public.registrar_ingreso('demo-ingreso-0002', jsonb_build_object('concepto', 'REPO', 'importe', 25, 'fondo', null,
      'vehiculo_id', v_veh3));
    reset role;
  end if;

  if v_nuevo then
  -- DEMO-V1 (4821 KTR) ya pagó las dos semanas anteriores a la actual, si son de la gestión operativa en curso (a inicios de gestión no hay más que cobrar).
  reset role;
  select coalesce(array_agg(s.lunes order by s.lunes), '{}') into v_prev
  from app.semanas_cobrables(v_org, v_hoy) s where s.lunes >= v_lunes - 14 and s.lunes < v_lunes;
  set local role authenticated;
  if cardinality(v_prev) > 0 then
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000a1","role":"authenticated"}', true);
    perform public.cobrar_hojas('d0000000-0000-4000-8000-000000000001', v_veh, v_prev, null, 90 * cardinality(v_prev), cardinality(v_prev)); -- ya pasaron: sin hoja
  end if;
  -- DEMO-V8 (7718 RTS) paga la semana actual con ahorro (lo cobra ADM: el concepto no está habilitado para AUX): así la caja de ahorro tiene un movimiento.
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
  perform public.cobrar_hojas('d0000000-0000-4000-8000-000000000002', (select id from app.vehiculo where org_id = v_org and codigo = 'DEMO-V8'),
    array[v_lunes], 20, 110);

  -- Egreso de ejemplo (OPE-02): la caja necesita saldo, así que antes entra el cobro de una hoja de DEMO-V7 (semana actual) en ventanilla.
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000a1","role":"authenticated"}', true);
  perform public.cobrar_hojas('d0000000-0000-4000-8000-000000000003', v_veh2, array[v_lunes], null, 90);
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
  perform public.registrar_egreso('demo-egreso-0001', jsonb_build_object('caja', 'ING', 'concepto', 'MATERIAL', 'importe', 45,
    'beneficiario', 'Librería Andina (ficticia)', 'glosa', 'Resmas de papel y tinta para ventanilla', 'respaldo', 'Factura 0001-2026 (ficticia)'));
  reset role;
  end if;
  -- CXC-01/02 y CXP-01/02: deudas ficticias, una de cada caso (con y sin efectivo, en Bs y en dólares, vencida, con rendición y con cobro parcial).
  -- Agrega las cuentas de deuda al plan que rige, los conceptos con su uso y su regla, y marca las cuentas que llevan el saldo por deuda.
  if exists (select 1 from app.concepto where org_id = v_org and codigo = 'DEUDAE') then
    raise notice 'las deudas de demostración ya existen';
  else
    v_hoy := app.hoy(v_org);
    v_anio := extract(year from v_hoy)::int;
    select p.id into v_plan from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde is not null order by p.vigente_desde desc limit 1;
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
    set local role authenticated;
    perform public.guardar_cuenta(v_plan, c.cod, c.nom, c.nat, c.clase, c.imp, c.cod in ('13', '14', '22', '23', '25'), c.mon, null)
    from (values
      ('13', 'Cuentas por cobrar y fondos a rendir Bs', 'deudora', 'activo', true, 'BOB'),
      ('14', 'Cuentas por cobrar USD', 'deudora', 'activo', true, 'USD'),
      ('22', 'Cuentas por pagar Bs', 'acreedora', 'pasivo', true, 'BOB'),
      ('25', 'Garantías de alquiler recibidas', 'acreedora', 'pasivo', true, 'BOB'),
      ('23', 'Cuentas por pagar USD', 'acreedora', 'pasivo', true, 'USD'),
      ('3', 'Patrimonio', 'acreedora', 'patrimonio', false, 'BOB'),
      ('31', 'Capital y deudas anteriores al sistema', 'acreedora', 'patrimonio', true, 'BOB'),
      ('42', 'Ganancia por diferencia de cambio', 'acreedora', 'ingreso', true, 'BOB'),
      ('6', 'Gastos financieros', 'deudora', 'gasto', false, 'BOB'),
      ('62', 'Pérdida por diferencia de cambio', 'deudora', 'gasto', true, 'BOB')) c (cod, nom, nat, clase, imp, mon)
    where not exists (select 1 from app.cuenta x where x.org_id = v_org and x.plan_id = v_plan and x.codigo = c.cod);
    if not exists (select 1 from app.serie where org_id = v_org and codigo = 'RC') then
      perform public.configurar_serie('RC', 'Cobros de deudas y préstamos', 0);
    end if;
    perform public.guardar_concepto('DEUDAE', 'Cobro de deuda o préstamo recibido', 'cobro_cxc', 'RC', null, true, true, true, '{CON}');
    perform public.guardar_concepto('DEUDAS', 'Pago de deuda o préstamo entregado', 'egreso', 'EG', null, true, true, true, '{CON}');
    perform public.fijar_uso_concepto('deuda_entrada', 'DEUDAE');
    perform public.fijar_uso_concepto('deuda_salida', 'DEUDAS');
    perform public.guardar_regla('DEUDAE', 'entrada', null, make_date(v_anio, 1, 1),
      '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');
    perform public.guardar_regla('DEUDAS', 'salida', null, make_date(v_anio, 1, 1),
      '[{"lado":"haber","caja":"origen","importe":"total"},{"lado":"debe","importe":"obligacion"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"62","importe":"diferencia_cambio"}]');
    -- La 13 se rinde (el dinero con cargo a rendir de más abajo); las demás solo se cobran o se pagan.
    perform public.marcar_cuenta_deuda(c.cod, c.tipo, c.cod = '13')
    from (values ('13', 'cobrar'), ('14', 'cobrar'), ('22', 'pagar'), ('23', 'pagar'), ('25', 'pagar')) c (cod, tipo);

    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
    -- La caja necesita fondos para prestar y pagar.
    perform public.registrar_ingreso('demo-ingreso-0003', jsonb_build_object('concepto', 'SALDOINI', 'importe', 5000, 'fondo', null,
      'pagador', 'Saldo inicial (ficticio)', 'glosa', 'Fondos para las deudas de demostración', 'respaldo', 'Acta 001 (ficticia)'));
    -- 1) Préstamo entregado en efectivo, en dos cuotas, con un cobro parcial.
    v_j := public.crear_obligacion_efectivo('demo-deuda-0001', jsonb_build_object('tipo', 'cobrar', 'cuenta', '13', 'caja', 'ING', 'importe', 500,
      'persona_id', (select id from app.persona where org_id = v_org and codigo = 'DEMO-03'), 'descripcion', 'Préstamo a socia (ficticio)',
      'cuotas', jsonb_build_array(jsonb_build_object('vencimiento', v_hoy + 30, 'importe', 250), jsonb_build_object('vencimiento', v_hoy + 60, 'importe', 250))));
    perform public.cobrar_pagar_obligacion('demo-cobro-0001', jsonb_build_object('obligacion_id', v_j ->> 'obligacion_id', 'caja', 'ING', 'importe', 200));
    -- 2) Dinero con cargo a rendir: 300 entregados, 200 rendidos con comprobante (queda 100 por devolver).
    v_j := public.crear_obligacion_efectivo('demo-deuda-0002', jsonb_build_object('tipo', 'cobrar', 'cuenta', '13', 'caja', 'ING', 'importe', 300,
      'persona_id', (select id from app.persona where org_id = v_org and codigo = 'DEMO-04'), 'descripcion', 'Dinero con cargo a rendir: viaje (ficticio)'));
    perform public.rendir_condonar_obligacion('demo-rend-0001', jsonb_build_object('obligacion_id', v_j ->> 'obligacion_id', 'clase', 'rendicion',
      'lineas', jsonb_build_array(jsonb_build_object('cuenta', '52', 'fondo', 'DEMO-ADM', 'importe', 200, 'comprobante', 'Factura 0045 (ficticia)'))));
    -- 3) Préstamo recibido en efectivo, con un pago parcial.
    v_j := public.crear_obligacion_efectivo('demo-deuda-0003', jsonb_build_object('tipo', 'pagar', 'cuenta', '22', 'caja', 'ING', 'importe', 1000,
      'persona_id', (select id from app.persona where org_id = v_org and codigo = 'DEMO-05'), 'descripcion', 'Préstamo recibido de un socio (ficticio)',
      'vencimiento', v_hoy + 90));
    perform public.cobrar_pagar_obligacion('demo-pago-0001', jsonb_build_object('obligacion_id', v_j ->> 'obligacion_id', 'caja', 'ING', 'importe', 400));
    -- 4) Deuda reconocida y vencida (multa), sin efectivo.
    perform public.crear_obligacion_sin_efectivo('demo-deuda-0004', jsonb_build_object('tipo', 'cobrar', 'cuenta', '13', 'moneda', 'BOB', 'importe', 120,
      'persona_id', (select id from app.persona where org_id = v_org and codigo = 'DEMO-06'), 'descripcion', 'Multa por inasistencia (ficticia)',
      'contrapartida', jsonb_build_object('cuenta', '43', 'fondo', 'DEMO-ADM'), 'vencimiento', v_hoy - 20));
    -- 5) Compra a crédito (por pagar), sin efectivo.
    perform public.crear_obligacion_sin_efectivo('demo-deuda-0005', jsonb_build_object('tipo', 'pagar', 'cuenta', '22', 'moneda', 'BOB', 'importe', 800,
      'persona_id', (select id from app.persona where org_id = v_org and codigo = 'DEMO-07'), 'descripcion', 'Compra de pasajes a crédito (ficticia)',
      'respaldo', 'Factura 1234 (ficticia)', 'contrapartida', jsonb_build_object('cuenta', '51', 'fondo', 'DEMO-ADM'), 'vencimiento', v_hoy + 15));
    -- 6) Deuda anterior al sistema, contra una cuenta patrimonial.
    perform public.crear_obligacion_sin_efectivo('demo-deuda-0006', jsonb_build_object('tipo', 'cobrar', 'cuenta', '13', 'moneda', 'BOB', 'importe', 250,
      'persona_id', (select id from app.persona where org_id = v_org and codigo = 'DEMO-08'), 'descripcion', 'Deuda anterior al sistema (ficticia)',
      'contrapartida', jsonb_build_object('cuenta', '31'), 'fecha', make_date(v_anio, 1, 1)));
    -- 7) Deuda en dólares (la tasa contable es la registrada hoy) cobrada en parte en bolivianos a 7,00.
    if not exists (select 1 from app.tipo_cambio where org_id = v_org and fecha = v_hoy) then
      perform public.guardar_tipo_cambio(v_hoy, 6.96, 'BCB', 'Comunicado del BCB (ficticio)');
    end if;
    v_j := public.crear_obligacion_sin_efectivo('demo-deuda-0007', jsonb_build_object('tipo', 'cobrar', 'cuenta', '14', 'moneda', 'USD', 'importe', 100, 'tasa_pactada', 6.96,
      'persona_id', (select id from app.persona where org_id = v_org and codigo = 'DEMO-01'), 'descripcion', 'Venta en dólares a cobrar (ficticia)',
      'contrapartida', jsonb_build_object('cuenta', '31')));
    perform public.cobrar_pagar_obligacion('demo-cobro-0002', jsonb_build_object('obligacion_id', v_j ->> 'obligacion_id', 'caja', 'ING', 'importe', 350, 'tc_real', 7));
    reset role;
  end if;

  -- AHO-01, FX-01 y BAN-01: una cuenta de banco, cajas en dólares, tasas de cambio, traspasos y un ahorro sin hoja. Va al final y con su propia guarda:
  -- `supabase db query` solo admite una sentencia, así que no puede ser otro bloque `do`.
  if exists (select 1 from app.caja where org_id = v_org and codigo = 'BNU') then
    raise notice 'las cuentas de banco, las tasas y los traspasos de demostración ya existen';
  else
    declare
      v_p uuid;
    begin
      v_hoy := app.hoy(v_org);
      v_anio := extract(year from v_hoy)::int;
    select id into v_plan from app.plan_cuentas where org_id = v_org and vigente_desde is not null order by vigente_desde desc limit 1;
    select id into v_p from app.persona where org_id = v_org and codigo = 'DEMO-01';

    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
    set local role authenticated;
    perform public.guardar_cuenta(v_plan, c.cod, c.nom, c.nat, c.clase, c.imp, c.aux, c.mon, null)
    from (values
      ('16', 'Bancos', 'deudora', 'activo', false, false, 'BOB'),
      ('161', 'Banco Unión Bs', 'deudora', 'activo', true, false, 'BOB'),
      ('162', 'Banco Unión USD', 'deudora', 'activo', true, false, 'USD'),
      ('17', 'Caja de ingresos USD', 'deudora', 'activo', true, false, 'USD'),
      ('18', 'Caja de ahorro USD', 'deudora', 'activo', true, false, 'USD'),
      ('24', 'Ahorro de afiliados USD', 'acreedora', 'pasivo', true, true, 'USD'),
      ('53', 'Diferencia de cambio', 'deudora', 'gasto', true, false, 'BOB'),
      ('57', 'Faltantes de caja', 'deudora', 'gasto', true, false, 'BOB'),
      ('63', 'Comisiones bancarias', 'deudora', 'gasto', true, false, 'BOB'),
      ('48', 'Intereses ganados en bancos', 'acreedora', 'ingreso', true, false, 'BOB'),
      ('47', 'Sobrantes de caja', 'acreedora', 'ingreso', true, false, 'BOB')) c (cod, nom, nat, clase, imp, aux, mon);
    perform public.guardar_caja('CJU', 'Caja de ingresos USD', 'ingresos', 'USD', '17');
    perform public.guardar_caja('AHU', 'Caja de ahorro USD', 'ahorro', 'USD', '18');
    perform public.guardar_cuenta_bancaria('BNU', 'Banco Unión Bs', 'Banco Unión (ficticio)', '10000-0001-DEMO', 'BOB', '161');
    perform public.guardar_cuenta_bancaria('BNUD', 'Banco Unión USD', 'Banco Unión (ficticio)', '10000-0002-DEMO', 'USD', '162');
    -- Lo que el banco cobra y abona por su cuenta.
    perform public.guardar_concepto('BCOMIS', 'Comisión del banco', 'egreso', 'EG', 'DEMO-ADM', false, true, true, '{CON}');
    perform public.guardar_concepto('BINTER', 'Interés del banco', 'ingreso_libre', 'IN', 'DEMO-ADM', false, true, true, '{CON}');
    perform public.guardar_regla('BCOMIS', 'salida', null, make_date(v_anio, 1, 1), '[{"lado":"debe","cuenta":"63","importe":"total","fondo":true},{"lado":"haber","caja":"origen","importe":"total"}]');
    perform public.guardar_regla('BINTER', 'entrada', null, make_date(v_anio, 1, 1), '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"48","importe":"total","fondo":true}]');
    perform public.fijar_uso_concepto('banco_comision', 'BCOMIS');
    perform public.fijar_uso_concepto('banco_interes', 'BINTER');
    -- Cierre del día: a dónde pasa cada caja y las cuentas del ajuste de arqueo.
    perform public.fijar_destino_cierre('ING', 'BNU');
    perform public.fijar_destino_cierre('CJU', 'BNUD');
    perform public.guardar_cuentas_arqueo('57', '47');
    perform public.configurar_serie('TR', 'Traspasos', 0);
    perform public.guardar_concepto('TRASP', 'Traspaso entre cajas', 'traspaso', 'TR', null, false, true);
    perform public.guardar_regla('TRASP', 'salida', null, make_date(v_anio, 1, 1),
      '[{"lado":"debe","caja":"destino","importe":"destino"},{"lado":"haber","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"42","importe":"diferencia_cambio"},{"lado":"debe","cuenta":"53","importe":"diferencia_cambio"}]');
    perform public.guardar_cuentas_cambio('42', '53', 'DEMO-ADM');
    perform public.guardar_regla('AHORRO', 'entrada', 'USD', make_date(v_anio, 1, 1),
      '[{"lado":"debe","caja":"origen","importe":"total"},{"lado":"haber","cuenta":"24","importe":"total","persona":true}]');
    perform public.guardar_regla('AHORRO', 'salida', 'USD', make_date(v_anio, 1, 1),
      '[{"lado":"debe","cuenta":"24","importe":"total","persona":true},{"lado":"haber","caja":"origen","importe":"total"}]');

    -- Tasas contables ficticias: la de ayer y la de hoy.
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
    if not exists (select 1 from app.tipo_cambio where org_id = v_org and fecha = v_hoy - 1) then
      perform public.guardar_tipo_cambio(v_hoy - 1, 6.96, 'BCB', 'Comunicado del BCB (ficticio)');
    end if;
    if not exists (select 1 from app.tipo_cambio where org_id = v_org and fecha = v_hoy) then
      perform public.guardar_tipo_cambio(v_hoy, 6.96, 'BCB', 'Comunicado del BCB (ficticio)');
    end if;

    -- Traspasos: solo si la caja de ingresos tiene con qué (depende de los cobros de la demo).
    reset role;
    if app.caja_saldo(v_org, (select id from app.caja where org_id = v_org and codigo = 'ING')) >= 200 then
      perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
      set local role authenticated;
      perform public.registrar_traspaso('demo-traspaso-0001', jsonb_build_object('origen', 'ING', 'destino', 'BNU', 'importe', 100,
        'referencia', 'Boleta de depósito 0001 (ficticia)', 'glosa', 'Depósito de lo cobrado'), false);
      perform public.registrar_traspaso('demo-traspaso-0002', jsonb_build_object('origen', 'BNU', 'destino', 'ING', 'importe', 20,
        'referencia', 'Cheque 0001 (ficticio)', 'glosa', 'Retiro para gastos menores'), false);
      perform public.registrar_traspaso('demo-traspaso-0003', jsonb_build_object('origen', 'ING', 'destino', 'CJU', 'importe', 69.60, 'recibido', 10,
        'glosa', 'Cambio de bolivianos a dólares'), false);
    else
      raise notice 'la caja de ingresos tiene menos de Bs 200: no se registran traspasos de demostración';
    end if;

    -- Un ahorro sin hoja, en bolivianos y otro en dólares (lo registra CON; AUX no ahorra).
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
    set local role authenticated;
    perform public.registrar_ahorro('demo-ahorro-0001', jsonb_build_object('persona_id', v_p, 'importe', 30, 'moneda', 'BOB'));
    perform public.registrar_ahorro('demo-ahorro-0002', jsonb_build_object('persona_id', v_p, 'importe', 10, 'moneda', 'USD'));
    reset role;
    end;
  end if;

  -- INV-01 y AUX-04: dos artículos ficticios y una compra al contado.
  if exists (select 1 from app.existencia where org_id = v_org) then
    raise notice 'los materiales de demostración ya existen';
  else
    v_hoy := app.hoy(v_org);
    select id into v_plan from app.plan_cuentas where org_id = v_org and vigente_desde is not null order by vigente_desde desc limit 1;
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
    set local role authenticated;
    perform public.guardar_cuenta(v_plan, c.cod, c.nom, c.nat, c.clase, true, false, 'BOB', null)
    from (values
      ('15', 'Inventario de panters', 'deudora', 'activo'),
      ('19', 'Inventario de letreros', 'deudora', 'activo'),
      ('44', 'Venta de materiales', 'acreedora', 'ingreso'),
      ('54', 'Costo de materiales vendidos', 'deudora', 'gasto')) c (cod, nom, nat, clase);
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
    perform public.crear_articulo(jsonb_build_object('codigo', a.cod, 'nombre', a.nom, 'precio', a.precio, 'cuenta_inventario', a.inv, 'cuenta_venta', '44', 'cuenta_costo', '54'))
    from (values ('PANTER', 'Panter', 35, '15'), ('LETRERO', 'Letrero de línea', 60, '19')) a (cod, nom, precio, inv);
    reset role;
    if app.caja_saldo(v_org, (select id from app.caja where org_id = v_org and codigo = 'ING')) >= 560 then
      set local role authenticated;
      perform public.comprar_articulos('demo-compra-0001', jsonb_build_object('forma', 'contado', 'respaldo', 'Factura 0002-2026 (ficticia)',
        'lineas', jsonb_build_array(jsonb_build_object('articulo', 'PANTER', 'cantidad', 10, 'importe', 200), jsonb_build_object('articulo', 'LETRERO', 'cantidad', 9, 'importe', 360))));
    end if;
    reset role;
  end if;

  -- CAN-01: cuota sindical, Pro-Canastón y multa, con un socio al día, uno a medias, uno marcado de antes y uno con multa.
  if exists (select 1 from app.concepto where org_id = v_org and requisito is not null) then
    raise notice 'los requisitos del Canastón de demostración ya existen';
  else
    declare
      v_g int;
      v_fabiola uuid := (select id from app.persona where org_id = v_org and codigo = 'DEMO-08');
      v_pedro uuid := (select id from app.persona where org_id = v_org and codigo = 'DEMO-06');
      v_previo boolean;
    begin
      v_hoy := app.hoy(v_org);
      v_anio := extract(year from v_hoy)::int;
      v_g := least(app.gestion_en_curso(v_org, v_hoy), v_anio); -- del 28 al 31 de diciembre, la que termina: la misma que abre el Kardex
      -- «Pagado antes del sistema» solo cabe en una gestión que ya había empezado cuando se creó la organización (marcar_requisito_previo).
      select (o.created_at at time zone o.zona_horaria)::date > app.inicio_gestion(v_org, v_g) into v_previo from app.org o where o.id = v_org;
      perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
      set local role authenticated;
      perform public.guardar_concepto('CUOTA', 'Cuota sindical', 'ingreso_restringido', 'IN', null, false, true, false, '{ADM,CON,AUX}');
      perform public.guardar_concepto('PROCAN', 'Pro-Canastón', 'ingreso_restringido', 'IN', null, false, true, false, '{ADM,CON,AUX}');
      perform public.guardar_concepto('MULTA', 'Multa por inasistencia', 'ingreso_libre', 'IN', null, true, true, false, '{ADM,CON,AUX}');
      perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
      perform public.guardar_tarifa('CUOTA', make_date(v_anio, 1, 1), 60); -- importes ficticios
      perform public.guardar_tarifa('PROCAN', make_date(v_anio, 1, 1), 140);
      perform public.guardar_tarifa('MULTA', make_date(v_anio, 1, 1), 50);
      perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
      perform public.guardar_regla(c.cod, 'entrada', null, make_date(v_anio, 1, 1),
        jsonb_build_array(jsonb_build_object('lado', 'debe', 'caja', 'origen', 'importe', 'total'), jsonb_build_object('lado', 'haber', 'cuenta', c.cta, 'importe', 'total')))
      from (values ('CUOTA', '45'), ('PROCAN', '49'), ('MULTA', '43')) c (cod, cta);
      perform public.fijar_requisito_concepto(c.cod, c.req) from (values ('CUOTA', 'cuota_sindical'), ('PROCAN', 'pro_canaston'), ('MULTA', 'multa')) c (cod, req);
      -- Juan (V1) y Fabiola (V8) pagaron las dos; Lucio (V7) solo la cuota; Pedro (V9) pagó antes del sistema (si la gestión lo admite); Rosario (V3 y V4) nada.
      perform public.registrar_ingreso('demo-canaston-' || c.n, jsonb_build_object('concepto', c.cod, 'importe', c.importe, 'fondo', null, 'gestion', v_g, 'persona_id', pe.id), true)
      from (values (1, 'CUOTA', 60, 'DEMO-01'), (2, 'PROCAN', 140, 'DEMO-01'), (3, 'CUOTA', 60, 'DEMO-08'), (4, 'PROCAN', 140, 'DEMO-08'), (5, 'CUOTA', 60, 'DEMO-07')) c (n, cod, importe, per)
      join public.v_personas pe on pe.codigo = c.per;
      perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
      perform public.marcar_requisito_previo(array[v_pedro], v_g, r, 'Demo: recibo del sistema anterior') from unnest(array['cuota_sindical', 'pro_canaston']) r where v_previo;
      perform public.crear_obligacion_sin_efectivo('demo-canaston-multa', jsonb_build_object('tipo', 'cobrar', 'cuenta', '13', 'moneda', 'BOB', 'importe', 50,
        'persona_id', v_fabiola, 'descripcion', 'Multa por inasistencia (ficticia)', 'contrapartida', jsonb_build_object('cuenta', '43', 'fondo', 'DEMO-ADM')));
      reset role;
    end;
  end if;

  -- CAJ-01: una caja por responsable, el banco de ahorros y quién usa cada caja. ING y AHO quedan como las de la contadora.
  -- Va al final: lo de arriba se registra cuando todavía hay una sola caja por tipo.
  if exists (select 1 from app.caja where org_id = v_org and codigo = 'IAU') then
    raise notice 'las cajas por responsable ya existen';
  else
    v_hoy := app.hoy(v_org);
    select id into v_plan from app.plan_cuentas where org_id = v_org and vigente_desde is not null order by vigente_desde desc limit 1;
    select s.lunes into v_lunes from app.semanas_cobrables(v_org, v_hoy) s order by s.lunes desc offset 1 limit 1;
    -- Los identificadores se leen antes de tomar el rol: a AUX, VEN y SEC las tablas no les dan todas las filas.
    select id into v_veh from app.vehiculo where org_id = v_org and codigo = 'DEMO-V4';
    select id into v_veh2 from app.vehiculo where org_id = v_org and codigo = 'DEMO-V5';
    select jsonb_object_agg(codigo, id) into v_j from app.persona where org_id = v_org and codigo in ('DEMO-03', 'DEMO-06');
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
    set local role authenticated;
    perform public.guardar_cuenta(v_plan, c.cod, c.nom, 'deudora', 'activo', c.imp, false, 'BOB', null)
    from (values ('10', 'Cajas por responsable y equipos', false), ('101', 'Caja de ingresos Bs, auxiliar', true), ('102', 'Caja de ingresos Bs, delegado', true),
      ('103', 'Caja de ahorro Bs, auxiliar', true), ('104', 'Caja de ahorro Bs, secretaria', true), ('163', 'Banco de ahorros Bs', true)) c (cod, nom, imp);
    perform public.guardar_caja('IAU', 'Caja de ingresos de la auxiliar', 'ingresos', 'BOB', '101');
    perform public.guardar_caja('IDE', 'Caja de ingresos del delegado', 'ingresos', 'BOB', '102');
    perform public.guardar_caja('AAU', 'Caja de ahorro de la auxiliar', 'ahorro', 'BOB', '103');
    perform public.guardar_caja('ASE', 'Caja de ahorro de la secretaria', 'ahorro', 'BOB', '104');
    perform public.guardar_cuenta_bancaria('BNA', 'Banco de ahorros Bs', 'Banco Unión (ficticio)', '10000-0003-DEMO', 'BOB', '163', 'ahorro');
    perform public.fijar_destino_cierre('IAU', 'BNU');
    perform public.fijar_destino_cierre('IDE', 'BNU');
    -- El ahorro contado pasa solo al banco de ahorros (AHO-07).
    perform public.fijar_destino_cierre(k, 'BNA') from unnest(array['AHO', 'AAU', 'ASE']) k;
    perform public.asignar_caja(a.u::uuid, a.tipo, 'BOB', a.caja)
    from (values
      ('00000000-0000-4000-8000-0000000000c1', 'ingresos', 'ING'), ('00000000-0000-4000-8000-0000000000c1', 'ahorro', 'AHO'),
      ('00000000-0000-4000-8000-0000000000d1', 'ingresos', 'ING'), ('00000000-0000-4000-8000-0000000000d1', 'ahorro', 'AHO'),
      ('00000000-0000-4000-8000-0000000000a1', 'ingresos', 'IAU'), ('00000000-0000-4000-8000-0000000000a1', 'ahorro', 'AAU'),
      ('00000000-0000-4000-8000-0000000000e1', 'ingresos', 'IDE'), ('00000000-0000-4000-8000-0000000000f1', 'ahorro', 'ASE')) a (u, tipo, caja);
    -- Un movimiento en cada caja nueva, menos la del delegado.
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000a1","role":"authenticated"}', true);
    perform public.cobrar_hojas('d0000000-0000-4000-8000-000000000004', v_veh,
      array[v_lunes], null, 90);
    perform public.registrar_ahorro('demo-ahorro-0003', jsonb_build_object('moneda', 'BOB', 'importe', 25,
      'persona_id', v_j ->> 'DEMO-03'));
    -- El delegado solo mira (ROL-06): la segunda hoja la vende Contabilidad y la caja del delegado queda en cero.
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
    perform public.cobrar_hojas('d0000000-0000-4000-8000-000000000005', v_veh2,
      array[v_lunes], null, 90);
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000f1","role":"authenticated"}', true);
    perform public.registrar_ahorro('demo-ahorro-0004', jsonb_build_object('moneda', 'BOB', 'importe', 15,
      'persona_id', v_j ->> 'DEMO-06'));
    -- Campaña de devolución abierta, para practicarla con la secretaria.
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
    perform public.guardar_campana_ahorro(v_hoy, v_hoy + 14, 'Comunicado 1 (ficticio)');
    reset role;
  end if;

  -- ACT-02: una categoría con sus cuentas, un equipo comprado antes del sistema y el concepto para cobrar una venta. La depreciación se practica en pantalla.
  if exists (select 1 from app.activo_categoria where org_id = v_org) then
    raise notice 'los activos de demostración ya existen';
  else
    v_hoy := app.hoy(v_org);
    v_anio := extract(year from v_hoy)::int;
    select id into v_plan from app.plan_cuentas where org_id = v_org and vigente_desde is not null order by vigente_desde desc limit 1;
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
    set local role authenticated;
    perform public.guardar_cuenta(v_plan, c.cod, c.nom, c.nat, c.clase, true, false, 'BOB', null)
    from (values
      ('108', 'Equipos de computación', 'deudora', 'activo'),
      ('109', 'Depreciación acumulada de equipos', 'acreedora', 'activo'),
      ('46', 'Ganancia por venta de activos', 'acreedora', 'ingreso'),
      ('55', 'Depreciación de activos', 'deudora', 'gasto'),
      ('58', 'Pérdida por baja de activos', 'deudora', 'gasto'),
      ('107', 'Deterioro acumulado de activos', 'acreedora', 'activo'),
      ('59', 'Deterioro de activos', 'deudora', 'gasto')) c (cod, nom, nat, clase);
    perform public.guardar_cuentas_activos('46', '58', '59', '107');
    perform public.guardar_activo_categoria('{"codigo":"EQUIPOS","nombre":"Equipos de computación","deprecia":true,"vida_util_anios":4,"cuenta_activo":"108","cuenta_gasto":"55","cuenta_acumulada":"109","fondo":"DEMO-ADM"}');
    perform public.guardar_concepto('VACTIVO', 'Venta de un activo', 'ingreso_libre', 'IN', null, false, true, true, '{CON}');
    perform public.guardar_regla_simple('VACTIVO', '46', false, true, null, make_date(v_anio, 1, 1));
    perform public.guardar_activo(null, jsonb_build_object('categoria', 'EQUIPOS', 'nombre', 'Computadora de secretaría (ficticia)', 'fecha_compra', make_date(v_anio - 1, 1, 10), 'costo', 4800,
      'dep_inicial', 1200, 'dep_inicial_hasta', make_date(v_anio - 1, 12, 31), 'ubicacion', 'Oficina'));
    perform public.registrar_asiento_manual('demo-activo-0001', jsonb_build_object('fecha', make_date(v_anio, 1, 1), 'glosa', 'Equipos al empezar a usar el sistema', 'respaldo', 'Inventario ficticio',
      'lineas', '[{"cuenta":"108","debe":4800},{"cuenta":"109","haber":1200},{"cuenta":"31","haber":3600}]'::jsonb));
    reset role;
  end if;

  -- Derecho al trabajo: DEMO-V12 paga cada semana a Bolsa Común en lugar de la hoja de ruta.
  if exists (select 1 from app.concepto where org_id = v_org and uso = 'derecho_trabajo') then
    raise notice 'el derecho al trabajo de demostración ya existe';
  else
    v_hoy := app.hoy(v_org);
    v_anio := extract(year from v_hoy)::int;
    select p.id into v_plan from app.plan_cuentas p where p.org_id = v_org and p.vigente_desde is not null order by p.vigente_desde desc limit 1;
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
    set local role authenticated;
    perform public.guardar_cuenta(v_plan, '404', 'Derecho al trabajo', 'acreedora', 'ingreso', true, false, 'BOB', null)
    where not exists (select 1 from app.cuenta x where x.org_id = v_org and x.plan_id = v_plan and x.codigo = '404');
    perform public.guardar_centro_costo('DEMO-BC', 'Bolsa Común', make_date(v_anio, 1, 1))
    where not exists (select 1 from app.centro_costo c where c.org_id = v_org and c.codigo = 'DEMO-BC');
    perform public.configurar_serie('DT', 'Derecho al trabajo', 0)
    where not exists (select 1 from app.serie where org_id = v_org and codigo = 'DT');
    perform public.guardar_concepto('DERECHO', 'Derecho al trabajo', 'ingreso_libre', 'DT', 'DEMO-BC', false, true, false, '{ADM,CON,AUX}');
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000c1","role":"authenticated"}', true);
    perform public.guardar_tarifa('DERECHO', make_date(v_anio, 1, 1), 60); -- importe ficticio, el mismo de la regla
    perform public.guardar_regla_simple('DERECHO', '404', false, true, null, make_date(v_anio, 1, 1));
    perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
    perform public.fijar_uso_concepto('derecho_trabajo', 'DERECHO');
    perform public.registrar_vehiculo_derecho(p_codigo => 'DEMO-V12', p_modalidad => 'hoja_ruta',
      p_linea_id => (select id from app.linea where org_id = v_org and codigo = 'L101'), p_placa => '4412DTR',
      p_titular_id => (select id from app.persona where org_id = v_org and codigo = 'DEMO-08'), p_motivo => 'Carta de la demostración (ficticia)');
    reset role;
  end if;

  -- Lo anterior a crear la organización no se debe. Una práctica sembrada con la gestión ya empezada la cuenta desde su primer día, como producción.
  -- Va al final: las marcas «recibo del sistema anterior» de arriba exigen que la gestión sea anterior al sistema.
  update app.org o set created_at = i.ini::timestamp at time zone o.zona_horaria
  from (select app.inicio_gestion(v_org, max(s.gestion)) as ini from app.semanas_cobrables(v_org, app.hoy(v_org)) s) i
  where o.id = v_org and i.ini <= app.hoy(v_org) and (o.created_at at time zone o.zona_horaria)::date > i.ini;

  -- El permiso del plan que se abrió arriba se cierra: la práctica arranca con los cambios cerrados.
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-0000000000d1","role":"authenticated"}', true);
  perform public.cerrar_permiso_plan();
end $$;
