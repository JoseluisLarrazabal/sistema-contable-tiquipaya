# Plan: deuda de hojas a fin de año y plan de pagos

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Origen | CEO, 22-dic, puntos 3b y 8 ([`fuentes/aclaraciones-ceo-2026-12-22.md`](fuentes/aclaraciones-ceo-2026-12-22.md)) |
| Rama | Por abrir, después de `feat/reglas-hojas` |
| Límite | El asiento de 2026 se registra el 31-dic |

## Idea

Una sola pieza para las tres cosas: **reconocer la deuda de hojas** de un vehículo y una gestión crea una deuda en `app.obligacion`, con su asiento. Las cuotas, los pagos, los recibos y la ficha ya existen en Cuentas.

| | Fin de año | Caso puntual | Seguir comprando (excepción) |
|---|---|---|---|
| Quién lo decide | La contadora, sobre la lista completa | La contadora, para un socio que debe un año o más | La contadora, para un vehículo |
| Asiento | Debe nivelaciones por cobrar (`1120103`) · Haber ingreso por nivelación, por fondo | Uno por gestión, con una línea por concepto: nivelación, multas, cuota y lo demás | El mismo |
| Desbloquea la venta | No: hay que pagarla entera | No | Sí, con motivo |

**Alcance mínimo de la excepción (22-dic):** el acuerdo de pago se hace fuera del sistema; aquí la contadora solo autoriza a seguir comprando, con motivo.

## Decisiones

1. **Durante el año no nace ninguna deuda sola.** El lineamiento de hojas lo prohíbe y el CEO pide un asiento al cierre. La contadora puede registrar a mano un caso puntual (contadora, 22-dic).
2. **Importe:** lo que falte según [`plan-reglas-hojas.md`](plan-reglas-hojas.md), al precio de esa gestión.
3. **Un reconocimiento por vehículo y gestión.** Si ya se reconoció, la nivelación que se cobra en ventanilla baja la deuda y **no vuelve a ser ingreso**.
4. La contadora ve la lista antes de registrar, con el total, y puede sacar vehículos. Los dados de baja también se proponen.
5. Una deuda pagada marca la gestión como nivelada en el kardex. Si se anula el pago, vuelve a faltar.
6. **Seguir comprando:** motivo obligatorio. La contadora puede retirar la autorización.
7. Todo queda en la bitácora, a la vista de los fiscalizadores.
8. **Se hace desde Cuentas por cobrar, no con el asiento manual.** Sin el enlace con el socio y la gestión, el pago posterior entraría otra vez como ingreso.
9. Una multa que ya está registrada como deuda no se vuelve a asentar: se muestra y se suma al total.
10. No imprime comprobante.

Mientras esto no esté, una multa se registra como «Deuda reconocida». La nivelación **no**: al cobrarla en ventanilla se contaría dos veces como ingreso.

## Confirmado por la contadora (22-dic)

El asiento de fin de año incluye también a quienes dejaron de trabajar y a quienes todavía están en plazo para nivelar.
