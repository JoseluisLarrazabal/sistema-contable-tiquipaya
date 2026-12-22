# Plan: hojas y frecuencias cobradas por anticipado (DEC-24)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | CEO, 21-dic: las hojas de 2027 vendidas en diciembre se registran como anticipos, y principio de devengado: «los ingresos y los gastos deben registrarse en la gestión contable en la que se generan económicamente, independientemente de cuándo se recibe o se entrega el dinero» |
| Rama | `feat/anticipos`, después de las activas. **Antes del 28-dic**: el asiento de una venta es inmutable |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic). La contadora confirma el pase el 22-dic |

## Estado: en pausa, no se construye todavía

El mismo 21-dic, después de lo anterior, el CEO envió un ejemplo que dice lo contrario del anticipo: hoja 01 de 2027 vendida el 28-dic-2026, fecha de devengado 28-dic-2026, **ingreso de la gestión contable 2026** y kardex de 2027. Supone que el derecho se otorga entero al emitir la hoja, «criterio pendiente de ratificación por la contadora».

- **Es lo que el sistema ya hace:** el asiento usa la fecha de la operación y el kardex, la gestión de la semana. Si la contadora lo ratifica, este plan se cancela sin escribir código.
- Si prefiere el anticipo, hay una salida sin desarrollo para el arranque: dos vigencias de la regla contable (`2150101` desde el 28-dic y `4110101` desde el 1-ene), ya validada en [`plan-cuentas-modelo/README.md`](plan-cuentas-modelo/README.md). Desde el 28-dic la ventanilla solo vende semanas de 2027, así que no mezcla gestiones. Este plan la reemplazaría en enero.
- **Hay que decidirlo antes de la primera venta del 28-dic:** su asiento no se modifica después.

Lo que sigue es el diseño del anticipo, por si se elige.

## Regla

1. Una semana cuya **gestión es posterior al año de la fecha de cobro** no es ingreso todavía: va al pasivo `2150101`. Las demás son ingreso el día que se cobran.
2. El **1 de enero** los anticipos de la gestión que empieza pasan a ingreso, con su reparto por fondo. No mueve dinero.
3. La gestión, no la semana, decide. La semana 1 de 2027 empieza el 28-dic-2026 y es entera de 2027.
4. **Nivelar una gestión pasada es ingreso del día que se paga.** Una semana sin comprar no genera deuda (contadora, 17-dic), así que no hubo un ingreso anterior que reconocer. Si existiera una cuenta por cobrar reconocida, el cobro baja esa cuenta y no es ingreso.
5. **Gastos:** los de una gestión que se pagan en la siguiente se registran como deuda con fecha de esa gestión (`/cuentas`, compra a crédito) y el pago baja la deuda. No necesita desarrollo.

## Diseño

- La cuenta de anticipo va en la configuración del concepto. El motor la usa en lugar de la de ingreso cuando se cumple la regla 1. Se descarta la salida prevista (dos vigencias de la regla contable): obliga a la contadora a cambiar reglas cada diciembre y clasifica por fecha de venta, no por gestión.
- Sin cuenta de anticipo configurada, la venta no se frena: queda pendiente de contabilizar, con su motivo, como cualquier otra.
- El pase es una acción de Contabilidad, avisada en la pantalla mientras haya anticipos por pasar. Un asiento de ajuste con fecha 1 de enero. Repetirlo no duplica: solo pasa lo que falta.
- **Anular en enero una venta de diciembre ya pasada** tiene que revertir también su parte del pase; si no, el pasivo queda con saldo al revés.
- El reparto por fondo del pase es el que regía en la fecha de la venta.

## Por confirmar (22-dic)

- ¿Un solo pase el 1 de enero? El principio que cita el CEO habla de la gestión, y así queda cumplido. Semana por semana daría el mismo resultado anual con 52 asientos más.

## Verificación

- Venta el 28, 29 y 31-dic de la semana 1 de 2027; el 1-ene; nivelación de 2026 el 29-dic; reparto por fondo; hoja y frecuencia.
- Pase: una vez, repetido, con una venta tardía entre medio, con una anulación antes y otra después.
- `2150101` queda en cero tras el pase; ingresos de 2026 sin hojas de 2027; caja = mayor.
