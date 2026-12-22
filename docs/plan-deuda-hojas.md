# Plan: deuda de hojas a fin de año y plan de pagos

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Origen | CEO, 22-dic, puntos 3b y 8 ([`fuentes/aclaraciones-ceo-2026-12-22.md`](fuentes/aclaraciones-ceo-2026-12-22.md)) |
| Rama | Por abrir, después de `feat/reglas-hojas` |
| Límite | El asiento de 2026 se registra el 31-dic |

## Idea

Una sola pieza para las dos cosas: **reconocer la deuda de hojas** de un vehículo y una gestión crea una deuda en `app.obligacion`, con su asiento. Las cuotas, los pagos, los recibos y la ficha ya existen en Cuentas.

| | Fin de año | Plan de pagos |
|---|---|---|
| Quién lo decide | La contadora, sobre la lista completa | La contadora, para un vehículo |
| Asiento | Debe nivelaciones por cobrar (`1120103`) · Haber ingreso por nivelación, por fondo | El mismo |
| Desbloquea la venta | No: hay que pagarla entera | Sí, mientras las cuotas estén al día |

## Decisiones

1. **Durante el año no nace ninguna deuda.** El lineamiento de hojas lo prohíbe y el CEO pide un asiento al cierre.
2. **Importe:** lo que falte según [`plan-reglas-hojas.md`](plan-reglas-hojas.md), al precio de esa gestión.
3. **Un reconocimiento por vehículo y gestión.** Si ya se reconoció, la nivelación que se cobra en ventanilla baja la deuda y **no vuelve a ser ingreso**.
4. La contadora ve la lista antes de registrar, con el total, y puede sacar vehículos. Los dados de baja no entran solos.
5. Una deuda pagada marca la gestión como nivelada en el kardex. Si se anula el pago, vuelve a faltar.
6. **Plan de pagos:** motivo obligatorio. Con una cuota vencida, la venta se vuelve a bloquear.
7. Los dos quedan en la bitácora, a la vista de los fiscalizadores.

## Por confirmar con la contadora

- Quien dejó de trabajar y no va a volver: ¿se le reconoce la deuda igual? Hoy: solo los vehículos sin baja.
- Si nivela dentro del plazo del año siguiente, ¿el asiento de fin de año incluye a los que todavía están a tiempo? Hoy: sí, a la fecha del cierre.
