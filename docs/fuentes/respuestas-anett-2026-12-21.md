# Respuestas de Anett a las siete preguntas (21-dic-2026)

Recibidas por medio del CTO. Anett marca casi todo como propuesta: **una propuesta no es una respuesta de la contadora**. Sin datos personales.

| # | Tema | Qué dice | Estado | Contra lo construido | Seguimiento |
|---|---|---|---|---|---|
| 1 | Precio de hojas atrasadas | Bs 90 por hoja | Propuesta. Falta confirmar para gestiones con otra tarifa | Igual hoy: se cobra el precio vigente el día del pago | DEC-27 |
| 2 | Radiomóvil con semanas atrasadas | Puede pagar la gestión nueva; lo anterior queda pendiente | Propuesta, falta aprobación | **Distinto:** `plan-nivelacion-frecuencias-2.md`, C1, bloquea la primera semana, por «es la misma ley para todos» (CTO, 21-dic) | DEC-27 |
| 3 | Volqueta | Cobro anual, en diciembre. No son 52 pagos semanales | Afirmado, sin decir quién lo confirmó. Coincide con la contadora del 17-dic | **Distinto:** C4 quita el pago anual y cobra por semana | DEC-27 |
| 4 | Hoja de ruta | Sigue preimpresa, una por semana, y un solo recibo para los pagos agrupados | Propuesta | La hoja preimpresa, igual. El recibo del total no existe | AUX-07 |
| 5 | Reparto de la frecuencia | No hay. QUIVO propone y la contadora sugiere | Pendiente | Completa a Administración | DEC-25 |
| 6 | Ahorro y arqueo | Se registra y arquea por separado. Los dólares en custodia no se depositan solos. Cuenta de banco propia, sin confirmar | Confirmado, salvo la cuenta | Igual. La caja sin destino configurado no hace pase | DEC-29 (nuevo) |
| 7 | Hojas de 2027 cobradas en diciembre | Ingreso directo de la gestión operativa 2027 desde el 28-dic | Falta validar su efecto en el cierre contable de 2026 | Igual: ingreso con fecha de venta y kardex de 2027. En los estados financieros es ingreso de **2026** | DEC-24 |

## Decisión del CTO sobre la 2 y la 3 (21-dic, noche)

«La volqueta también paga semana a semana, lo del único pago es para cuando no pagan y quieren Canastón, es el mismo procedimiento para todos.» Prevalece sobre las respuestas 2 y 3: se mantiene lo construido (C1 y C4). Falta el precio semanal de la volqueta (SIS-141).

## Error del plan que salió al revisar la 3

C4 dice que quien quiera pagar el año junto elige todas sus semanas en un recibo. **No es así para un pago adelantado:** `semanas_cobrables` llega hasta la semana siguiente a la actual. En la semana 52 se puede pagar junto el año que termina; el que empieza, no.

## Alta a mitad de gestión

La contadora confirmó (DEC-27, 21-dic) que el radiomóvil nuevo paga desde su incorporación. `faltante_hojas_a` le exige las 48 semanas completas. No afecta al 28-dic, porque 2026 se carga a mano; sí al paso de 2027 a 2028. Falta saber cuántas semanas se exigen (DEC-04).
