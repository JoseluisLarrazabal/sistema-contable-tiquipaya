-- URGENTE: conceptos de «Otros ingresos» del libro de trabajo de abril
-- Solo los 15 conceptos de ingreso_libre (ingreso_libre, serie IN, importe libre).
-- Idempotente: no duplica si ya existen (on conflict do nothing).
-- Org de producción: de66e88a-c8e1-4b2c-91cc-58ced5bacb76
-- Nota: sin regla contable → los cobros quedan «pendiente» hasta que la contadora
-- configure la cuenta en pantalla (o se agregue por migración aparte).

insert into app.concepto (org_id, codigo, nombre, naturaleza, serie, importe_libre, roles_habilitados, activo, moneda, exige_persona)
values
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'VENTA-DE-HOJA-DE-CIR', 'VENTA DE HOJA DE CIRCULACION SEMANAL', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'NIVELACION-DE-HOJAS-', 'NIVELACION DE HOJAS 2025', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'VENTA-DE-FRECUENCIA-', 'VENTA DE FRECUENCIA RADIO MOVIL SAN MIGUEL', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'CAMBIO-DE-NOMBRE', 'CAMBIO DE NOMBRE', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'CAMBIO-DE-HERRAMIENT', 'CAMBIO DE HERRAMIENTA', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'AFILIACION-NUEVO-RAD', 'AFILIACION NUEVO RADIO MOVIL SAN MIGUEL', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'HABILITACION-FAS', 'HABILITACION FAS', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'ALQUILER-DEPARTAMENT', 'ALQUILER DEPARTAMENTO', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'AMORTIZACION-PLAN-DE', 'AMORTIZACION PLAN DE PAGOS SOCIOS', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'COBRO-MULTA-POR-INAS', 'COBRO MULTA POR INASISTENCIA REUNION', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'REPOSICION-DE-MATERI', 'REPOSICION DE MATERIAL', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'ALQUILER-LAVADERO', 'ALQUILER LAVADERO', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'ALQUILER-DE-AUDITORI', 'ALQUILER DE AUDITORIO', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'VENTA-PREMATURA', 'VENTA PREMATURA', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false),
  ('de66e88a-c8e1-4b2c-91cc-58ced5bacb76', 'VENTA-DE-HOJA-DE-C-2', 'VENTA DE HOJA DE CIRCULACION SEMANAL - DERECHO DE TRABAJO', 'ingreso_libre', 'IN', true, '{ADM,CON}', true, 'BOB', false)
on conflict (org_id, codigo) do nothing;
