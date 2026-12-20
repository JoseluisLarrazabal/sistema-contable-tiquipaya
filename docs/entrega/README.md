# Entrega y validación — Anett

Este directorio centraliza los entregables de los 15 issues asignados en Linear (11 abiertos y 4 terminados) y el registro de avance por fecha. Los entregables se versionan aquí y el CTO registra los enlaces en los issues correspondientes.

## Reglas de evidencia

- Usar únicamente datos ficticios. No incluir nombres, carnets, placas, correos ni teléfonos reales.
- No incluir precios reales ni tarifario vigente; los precios de prueba se inventan para DEMO-01.
- Cada caso UAT debe tener resultado, evidencia y fecha.
- Un caso fallido se vuelve a probar después de la corrección.
- Las actas se firman después de ejecutar las pruebas, no antes.

## Tareas asignadas y fechas

Revisión del 20-dic-2026. Las fechas y prioridades son las de Linear.

| Issue | Tarea | Vence | Estado | Próximo paso |
|---|---|---|---|---|
| SIS-136 | DEC-24 Hojas y frecuencias cobradas antes del 1 de enero: ¿ingreso o anticipo? | 22-dic-2026 (Urgent) | Backlog | Preguntar a la contadora y registrar respuesta, fecha y evidencia. Si no responde, aplicar el valor por defecto del issue. |
| SIS-137 | DEC-25 Reparto de cada hoja de Bs 90 entre los cinco fondos | 22-dic-2026 (Urgent) | Backlog | Confirmar si el reparto sigue vigente en 2027, cómo se reparten nivelación y frecuencia y a qué fondo van otros ingresos. |
| SIS-141 | DEC-27 Hojas 2026 por vehículo y forma de cobrar la nivelación | 22-dic-2026 (Urgent) | Backlog | Avisar a la contadora que necesita la lista de hojas 2026 por vehículo para el 28-dic y hacer las preguntas del issue. Incluir la duda del CTO sobre el radiomóvil que entra a mitad de año. |
| SIS-138 | DEC-26 Revisión del plan de cuentas V1.1 con la contadora | 23-dic-2026 (Urgent) | Backlog | Preparar la revisión de `docs/plan-cuentas-modelo/` y registrar respuestas sobre códigos, cuentas inactivas y titularidad de fondos. |
| SIS-139 | CAT-02 Ficha de cada concepto de cobro y pago con su cuenta contable | 23-dic-2026 (High) | Done | `mapa_conceptos.csv` con las seis columnas y repetidos resueltos; entregado en PR propio. Queda validar con la contadora DEC-25 (fondo) y los casos `por validar`. |
| SIS-140 | QA-05 Casos de prueba con los asientos guía del plan de cuentas | 29-dic-2026 (High) | Done | `asientos_guia.csv` creado desde las páginas 24–27 del plan V1.0, con códigos V1.1, 40 casos y Debe = Haber; entregado en PR propio. |
| SIS-23 | COM-01 Formatos imprimibles de recibos y comprobantes | Sin fecha (Urgent) | Backlog con avance parcial | Validar recibos HR, AH y MV contra los formatos de la contadora. Faltan usuario/origen, ticket térmico de 8 cm, comprobantes y prueba con impresora. |
| SIS-47 | CAP-01 Capacitación de ventanilla y arqueo antes del go-live | Sin fecha (Urgent) | Backlog con avance parcial | Acordar fecha con la auxiliar y la contadora, ejecutar el día simulado y firmar. Depende de ARQ-05. |
| SIS-57 | IMP-01 UAT incremental por milestone | Sin fecha (Urgent) | Backlog con avance parcial | Ejecutar la UAT desde la demo del 18-dic y completar la matriz con un acta por caso. |
| SIS-111 | IMP-02 Manual, capacitación presencial y acta de aceptación | Sin fecha (Urgent) | Backlog con avance parcial | Completar el manual, preparar la capacitación y el acta. Depende de que las pantallas estén estables. |
| SIS-56 | QA-03 Reproducir un día completo de operación con datos ficticios | Sin fecha (High) | Backlog con avance parcial | Conciliar el día ficticio contra REP-04 y confirmar con la contadora si el reporte general incluye el ahorro. |
| SIS-115 | DEC-14 Ahorro: clasificación contable y fecha de la devolución anual | 13-dic-2026 | Done | — |
| SIS-117 | DEC-03 Estructura de tarifas y conceptos habilitados para la auxiliar | 13-dic-2026 | Done | — |
| SIS-118 | DEC-06 Denominaciones USD, formato del arqueo y tamaño de recibos | 13-dic-2026 | Done | — |
| SIS-134 | DEMO-01 Datos ficticios para probar el sistema completo | Sin fecha | Done | — |

## Registro de avance

| Fecha | Hecho | Evidencia |
|---|---|---|
| 15-dic-2026 | El CTO reorienta los entregables a datos ficticios y sistema vacío (0 km). | Comentarios en Linear y documentos de `docs/entrega/`. |
| 17-dic-2026 | Se suben los entregables iniciales de los 9 issues originales. | Commit `b937d29` y PR #22. |
| 17-dic-2026 | Autoevaluación de criterios: 8 issues quedan en «NO CUMPLE AÚN» con pendientes concretos. | Comentarios en Linear. |
| 18-dic-2026 | El CTO pide cambios en PR #22 y llegan las respuestas de la contadora (entregas 01 y 02). Se aplican correcciones. | Revisión del CTO y commits `7c3b339` y `a2c289d`. |
| 18-dic-2026 | PR #22 actualizado en `origin/anett/entrega-uat`; sigue abierto y en «Changes requested». | PR #22. |
| 20-dic-2026 | Revisión de las 15 tareas asignadas, prioridades y fechas en Linear. | Este README. |
| 20-dic-2026 | Se descartan los cambios no asignados (arqueo, materiales y REP-04) y se actualiza la rama local con `origin/main`. | Commit local `8d86079`; árbol de trabajo sin cambios de código. |
| 20-dic-2026 | SIS-139 y SIS-140 entregados: `mapa_conceptos.csv` completo y `asientos_guia.csv` con los asientos guía. | `docs/plan-cuentas-modelo/`; PR propio. |
| 20-dic-2026 | Correcciones del CTO en PR #22: fila 21 del día esperado con importe 0.00, fila 17 de ahorro en térmica movida al 28-dic y reposición sin costo ni inventario. | `QA-03-dia-esperado.csv` y `DEC-03-tarifario.csv`. |
| 20-dic-2026 | Reposición queda como servicio sin stock también en la demo: `conceptos.csv` pasa de `material` a `ingreso_libre`; el cargador ya no le pide `costo_unitario`. | `demo/conceptos.csv` y `demo/cargar-demo.sh`. |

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

1. Antes del 22-dic-2026: enviar las consultas de SIS-141, SIS-136 y SIS-137 a la contadora y registrar la respuesta en Linear. Si no hay respuesta, dejar escrito el valor por defecto.
2. Antes del 23-dic-2026: revisar el plan V1.1 con la contadora (SIS-138) y completar `mapa_conceptos.csv` (SIS-139).
3. Antes del 29-dic-2026: crear `asientos_guia.csv` (SIS-140).
4. Mientras se esperan respuestas, avanzar en los entregables parciales SIS-23, SIS-56, SIS-47, SIS-57 y SIS-111. Estos dependen de desarrollo (formatos, REP-04, arqueo y pantallas estables) y de la contadora.
5. Cerrar PR #22 cuando el CTO revise y apruebe los cambios solicitados.
