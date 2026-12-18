# Entrega y validación — Anett

Este directorio centraliza los entregables de los 9 issues asignados en Linear. Los entregables se versionan aquí y el CTO registra los enlaces en los issues correspondientes.

## Reglas de evidencia

- Usar únicamente datos ficticios. No incluir nombres, carnets, placas, correos ni teléfonos reales.
- No incluir precios reales ni tarifario vigente; los precios de prueba se inventan para DEMO-01.
- Cada caso UAT debe tener resultado, evidencia y fecha.
- Un caso fallido se vuelve a probar después de la corrección.
- Las actas se firman después de ejecutar las pruebas, no antes.

## Estado de los issues

| Issue | Tarea | Estado actual | Pendiente principal |
|---|---|---|---|
| SIS-117 | DEC-03 Tarifas y conceptos habilitados | Tarifario actualizado con calendario operativo y frecuencias separadas (radiomóvil y volqueta); sin precios reales | Validación del CTO |
| SIS-115 | DEC-14 Ahorro y devolución anual | Alineado con las respuestas 06–08 de la contadora; sistema nuevo arranca en 0 km | Validación del CTO y firmas de aprobación |
| SIS-118 | DEC-06 Impresora, arqueo y denominaciones | Impresora Epson EcoTank L3310 por red, ticket térmico 80 mm solo para AH; reporte general no incluye ahorro; preparación técnica y acta UAT listas | Ejecutar UAT con la contadora, firma del acta, sin acceso físico a la impresora y series anuales pendientes |
| SIS-134 | DEMO-01 Datos ficticios | Cumple criterios: cargador verificado, limpiador, escenarios documentados y datos solo ficticios | Crecer con los datos de módulos que se implementen; cargador oficial `pnpm db:demo` |
| SIS-56 | QA-03 Día completo ficticio | Día base y casos de las entregas 01 y 02 documentados; DEMO-01 coincide al cargar; la contadora confirmó que el reporte general no incluye ahorro | Conciliar contra REP-04 y ejecutar UAT |
| SIS-23 | COM-01 Recibos y comprobantes | Matriz actualizada: ticket térmico 80 mm solo AH, impresora Epson EcoTank L3310 por red, usuario/origen/fecha y hora | Mostrar usuario y origen, venta de materiales y prueba con impresora |
| SIS-57 | IMP-01 UAT incremental | Guion y matriz UAT con orden P0 y perfiles de usuario | Ejecutar la UAT desde la demo del 18-dic y firmar actas |
| SIS-47 | CAP-01 Capacitación | Guion ordenado por prioridad P0 del 28-dic y perfiles de usuario | ARQ-05, agendar y ejecutar el día simulado; dejar firmas |
| SIS-111 | IMP-02 Manual y acta | Índice, perfiles y capítulo de puesta en marcha del sistema vacío | Manual completo con capturas, capacitación y acta firmada |

## Entregables DEMO-01

- [`demo/README.md`](demo/README.md): comandos y estado; el cargador oficial es `pnpm db:demo`.
- [`demo/escenarios.md`](demo/escenarios.md): escenario documentado por funcionalidad con resultado esperado.
- [`demo/cargar-demo.sh`](demo/cargar-demo.sh): versión de escenarios de QA-03; deja la base local con datos ficticios.
- [`demo/limpiar-demo.sh`](demo/limpiar-demo.sh): segundo comando deja la base local vacía otra vez.
- [`qa/QA-03-dia-esperado.csv`](qa/QA-03-dia-esperado.csv): cálculo a mano del día ficticio y casos de las entregas 01 y 02.
- [`qa/QA-03-conciliacion.csv`](qa/QA-03-conciliacion.csv): totales esperados por caja y estado de conciliación.
- [`decisiones/DEC-03-tarifario.csv`](decisiones/DEC-03-tarifario.csv): estructura de conceptos y precios ficticios (sin datos reales).
- [`comprobantes/COM-01-comparacion.csv`](comprobantes/COM-01-comparacion.csv): comparación campo a campo del formato contra AUX-06.
- [`uat/guion-uat.md`](uat/guion-uat.md): orden P0, perfiles de usuario y diferencia entre pruebas técnicas y de aceptación.
- [`uat/matriz-uat.csv`](uat/matriz-uat.csv): casos de UAT con datos ficticios.
- [`uat/acta-aceptacion-uat.md`](uat/acta-aceptacion-uat.md): acta de aceptación con espacios para resultados, observaciones y firmas; estado pendiente.

## Orden de trabajo

1. Cerrar DEC-06: ejecutar la UAT con la contadora, firmar el acta y probar la impresora Epson EcoTank L3310 por red cuando haya acceso físico.
2. Completar DEMO-01 con los escenarios de los módulos a medida que se implementen; pedir escenarios nuevos en un issue.
3. Ejecutar UAT desde la demo del 18-dic, con prioridad en venta de hojas, frecuencias, egresos y pagos.
4. Validar QA-03 y COM-01 cuando existan reportes (REP-04) y prueba con impresora.
5. Ejecutar CAP-01 y finalizar IMP-02 antes del go-live.
