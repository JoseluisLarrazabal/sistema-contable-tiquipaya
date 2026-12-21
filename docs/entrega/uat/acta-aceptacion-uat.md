# Acta de aceptación UAT

**Estado general:** Pendiente de ejecución — **NO aprobada**

Este acta separa las pruebas técnicas ejecutadas por el equipo de las pruebas de aceptación ejecutadas por la contadora. Una UAT no se registra como aprobada hasta que la contadora la ejecute y firme.

## Identificación

- Versión evaluada:
- Fecha de inicio:
- Fecha de cierre:
- Ambiente: entorno de pruebas local con datos ficticios (DEMO-01)
- Alcance: SIS-118 / DEC-06 y casos P0 del 28-dic definidos en `matriz-uat.csv`

## A. Pruebas técnicas del equipo

Estas pruebas verifican el sistema. No son aceptación de la contadora.

| Caso | Módulo | Resultado (Cumple / No cumple / Parcial) | Evidencia | Fecha | Responsable |
|---|---|---|---|---|---|
| Revisión de funcionalidades implementadas | — |  |  |  |  |
| Carga de datos ficticios DEMO-01 | DEMO-01 |  |  |  |  |
| Revisión de campos del recibo contra formato original | COM-01 |  |  |  |  |
| Revisión de impresión HR y AH en hoja carta | AUX-06 |  |  |  |  |
| Prueba de ticket térmico 80 mm (Epson EcoTank L3310 por red) | AUX-06 |  |  |  |  |

Observaciones técnicas:

-

## B. Pruebas de aceptación de la contadora

Estas pruebas se ejecutan con la contadora y se registran en `matriz-uat.csv`.

| Caso UAT | Módulo | Resultado (Aprobado / Aprobado con observaciones / Rechazado / Pendiente) | Resultado obtenido | Observaciones | Evidencia | Retest | Fecha | Probado por |
|---|---|---|---|---|---|---|---|---|
| UAT-08 | AUX-06/COM-01 | Pendiente |  |  |  |  |  |  |
| UAT-21 | REP-04 | Pendiente |  |  |  |  |  |  |
| UAT-23 | AHO-01/REP-03 | Pendiente |  |  |  |  |  |  |
|  |  |  |  |  |  |  |  |  |

## C. Incidencias encontradas

| ID | Descripción | Severidad | Origen (técnica / aceptación) | Responsable | Fecha compromiso | Retest | Estado |
|---|---|---|---|---|---|---|---|
| INC-01 | AUX-06 imprime HR y AH en hoja carta; falta modo ticket térmico 80 mm para AH | Alta | Técnica |  |  |  | Abierta |
| INC-02 | El recibo no muestra usuario responsable ni origen de la operación | Alta | Técnica |  |  |  | Abierta |
| INC-03 | Venta de materiales no implementada | Media | Técnica |  |  |  | Abierta |
| INC-04 | Impresión por lotes no implementada | Media | Técnica |  |  |  | Abierta |
| INC-05 | Sin acceso físico a la impresora para prueba real | Alta | Técnica |  |  |  | Abierta |

## D. Resultado general de la UAT

- [ ] Aprobada
- [ ] Aprobada con observaciones
- [ ] Rechazada
- [x] Pendiente de ejecución

No marcar como aprobada hasta ejecutar las pruebas de aceptación.

## E. Firmas

| Rol | Nombre | Firma | Fecha |
|---|---|---|---|
| Contadora |  |  |  |
| Representante técnico |  |  |  |
| Administrador / CTO |  |  |  |
