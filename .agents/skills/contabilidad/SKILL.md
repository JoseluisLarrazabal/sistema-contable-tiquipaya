---
name: contabilidad
description: Skill para analizar la complejidad contable y operativa del Sistema Contable Tiquipaya. Usar al planificar o implementar módulos que toquen ingresos, fondos, caja, hojas, frecuencias, nivelación, Canastón, ahorros y reportes.
---

# Contabilidad — Sistema Contable Tiquipaya

## Propósito
Ayudar a analizar la complejidad del proyecto antes de programar. Un cambio contable afecta varios módulos a la vez. Revise esta guía antes de tocar código.

## Dos calendarios independientes
- **Gestión operativa**: 52 semanas. La semana 01 de 2027 empieza el 28/12/2026.
- **Gestión contable**: ejercicio del 1/1 al 31/12.
- Una hoja vendida del 28 al 31/12/2026 es **ingreso de 2026**, aunque en el kardex sea 2027 semana 01. No es anticipo.
- La gestión operativa no determina la gestión contable del asiento.

## Reglas de negocio confirmadas
- Hoja semanal Bs 90. Distribución por fondos: Administración 57, Pro-Canastón 18, Pro-Deporte 3, Pro-Festividad 6, FAS 6.
- Mínimo 48 hojas por gestión. Inactividad anual completa: 52 hojas para reincorporarse.
- Si falta menos de 12 hojas, se nivela hasta 48. Si falta más de 12, paga las 52.
- Nivelación no da Canastón retroactivo. Semanas atrasadas dentro del plazo sí cuentan para Canastón.
- Ahorro: recepción hasta el 30-nov. Reanudación en la semana 01 de la gestión nueva.
- Caja M/E: custodia propia es activo. Dos auxiliares (caja operativa M/E 0001, efectivo propio en custodia 0002). Traspaso sin ingreso ni gasto. Ajuste cambiario al cierre contra resultado (ganancia 4.2.1.02.02 / pérdida 6.3.1.02.02). La contadora autoriza antes de contabilizar.
- Ajustes de caja: solo la contadora autoriza. Bitácora con motivo, importe, fecha, responsable. Depósito bancario en fecha real.
- Roles: Superadministrador (QUIVO) todo; Contadora todo y única que cambia precios; Auxiliar cobra y registra/consulta ahorro; Secretaria de ahorro solo ahorro; Delegado vende hojas y ve; Fiscalizadores solo ven.

## Módulos afectados por un cambio contable
- `src/app/(app)/cobrar` — cobro en ventanilla.
- `src/app/(app)/caja` — arqueo y movimientos.
- `src/app/(app)/ahorros` — ahorros y devoluciones.
- `src/lib/*` — lógica de negocio y pruebas.
- `supabase/migrations` — tablas, funciones, RLS.
- `supabase/tests/database` — pgTAP.
- Recibos impresos y reportes (Libro Diario, Mayor, fondos).

## Checklist antes de programar
1. ¿El cambio toca ingresos? Verifique la gestión contable del asiento, no solo la operativa.
2. ¿Afecta fondos? Mantenga la distribución analítica sin duplicar ingresos.
3. ¿Afecta caja? Registre fecha real y moneda.
4. ¿Afecta kardex? Use gestión operativa y semana, no fecha ISO.
5. ¿Requiere autorización? Solo contadora para ajustes, precios y cierre.
6. ¿Hay prueba? Agregue prueba en `src/**/*.test.ts` y/o pgTAP.
7. ¿Abre PR por tarea y no une a main? Sí.

## Complejidad típica
- Alto: cambios que cruzan caja + contabilidad + kardex + reportes.
- Medio: un solo módulo con RLS y prueba.
- Bajo: texto, formato o ajuste de UI.

## Referencias
- `docs/entrega/README.md`
- `docs/plan-fondos-nivelacion-frecuencias.md`
- `docs/plan-28-dic.md`
- Lineamientos QUIVO V1.0 (Descargas).
