# Guion UAT — orden y perfiles

La UAT se ejecuta sobre el entorno de pruebas con datos ficticios de DEMO-01. Cada caso se registra en `matriz-uat.csv` y en un acta (`acta-caso.md`). No se usan datos reales.

## Pruebas técnicas y pruebas de aceptación

- Las **pruebas técnicas** las ejecuta el equipo. Verifican funcionalidades implementadas e incidencias. No son aceptación.
- Las **pruebas de aceptación** las ejecuta la contadora. Se registran como Aprobado, Aprobado con observaciones, Rechazado o Pendiente.
- El acta de aceptación general está en `acta-aceptacion-uat.md`, con espacios para resultados, observaciones y firmas. Su estado inicial es **Pendiente de ejecución — NO aprobada**.
- No registrar como aprobada una UAT que todavía no se ejecutó.

## Orden de prioridad (P0 del 28-dic)

1. Venta de hojas de ruta.
2. Venta de frecuencias (radiomóvil y volqueta, por semana).
3. Egresos.
4. Pagos.
5. Ahorro y ticket térmico.
6. Calendario operativo, correlativos anuales y nivelación.
7. CxC, préstamo, precios e impresión por lotes.
8. Arqueo y reportes.

## Perfiles de usuario

Cada persona usa su propio usuario; nunca una cuenta compartida.

| Perfil | Uso en UAT |
|---|---|
| Contadora | Precios, egresos, pagos, correcciones, arqueo y reportes |
| Auxiliar | Venta de hojas, frecuencias y materiales; recibos |
| Secretaria especial | Devolución ordinaria de ahorros y ahorro habitual |
| Delegado | Solo mira; cobrar está apagado |
| Comisión fiscalizadora | Solo lectura |
| Superadministrador | Administración del sistema |

## Funcionalidades disponibles para validación con la contadora

Disponibles en `main`: socios y vehículos; cobro de hoja de ruta; cobro de ahorro; recibos HR y AH en hoja carta; reimpresión y anulado; caja diaria (consulta de cajas y movimientos).

No disponibles todavía: ticket térmico 80 mm, usuario y origen en el recibo, venta de materiales, frecuencias, egresos y pagos, kardex/Canastón, CxC/CxP, préstamo USD, reportes REP-04 y impresión por lotes.

## Casos mínimos

Ver `matriz-uat.csv`. Incluye los casos de la entrega 01 y de la sección 07 de la entrega 02: hoja del 28-dic, primer asiento de 2027, cobro parcial de CxC, interés mensual de préstamo, frecuencia semanal de volqueta, recibo de ahorro en térmica (80 mm, Epson EcoTank L3310 por red), ahorro independiente del reporte general, nivelación que bloquea, precios e impresión por lotes.
