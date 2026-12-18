# Guion UAT — orden y perfiles

La UAT se ejecuta sobre el entorno de pruebas con datos ficticios de DEMO-01. Cada caso se registra en `matriz-uat.csv` y en un acta (`acta-caso.md`). No se usan datos reales.

## Orden de prioridad (P0 del 28-dic)

1. Venta de hojas de ruta.
2. Venta de frecuencias (radiomóvil semanal y volqueta anual).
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
| Secretaria especial | Ahorros y devolución ordinaria |
| Delegado | Venta de hojas; no edita |
| Comisión fiscalizadora | Solo lectura |
| Superadministrador | Administración del sistema |

## Casos mínimos

Ver `matriz-uat.csv`. Incluye los casos de la entrega 01 y de la sección 07 de la entrega 02: hoja del 28-dic, primer asiento de 2027, cobro parcial de CxC, interés mensual de préstamo, frecuencia anual de volqueta, recibo de ahorro en térmica, nivelación que bloquea, precios e impresión por lotes.
