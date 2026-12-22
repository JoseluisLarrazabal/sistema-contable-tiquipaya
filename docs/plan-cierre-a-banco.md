# Plan: cierre del día, arqueo y pase automático a banco (BAN-01, ARQ)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | Contadora, por Anett, 21-dic: «después de hacer el arqueo del día se crea un asiento contable de manera automática para pasar a la cuenta de banco e inician el saldo con 0,00». El CEO dijo lo mismo ese día: todo el efectivo va al banco a la mañana siguiente y la caja empieza en cero |
| Orden | CEO, 21-dic, 20:13: «tiene que ser posible cerrar día», después se hace el arqueo, y «luego de validar el arqueo, el asiento automático de caja como primer asiento del día siguiente» |
| Reemplaza | «No se implementa un traslado incondicional» (17-dic) y la decisión 6 de [`plan-ahorro-cambio-bancos.md`](plan-ahorro-cambio-bancos.md) en lo que toca al ahorro |
| Rama | `feat/cierre-a-banco`, cuando se libere una de las tres activas |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

## Diseño

### 1. Cerrar el día

1. CON o ADM cierra el día desde Cajas y arqueo. Es de todo el sindicato, no de una caja.
2. Con el día cerrado no entra ninguna operación con esa fecha: cobros, ingresos, egresos, ahorros, traspasos, deudas con efectivo ni anulaciones. El mensaje dice que el día está cerrado y quién lo cerró.
3. Se controla en la base, en un solo punto (al insertar la operación), no en cada pantalla. Cierre y cobro se serializan: el cobro entra antes del cierre o se rechaza.
4. Se puede reabrir, con motivo y registro en la bitácora, **mientras no haya un arqueo validado de ese día**. Después, los errores se corrigen con una anulación al día siguiente.
5. Un ajuste contable sin caja ni banco (CTB-04) sí puede llevar la fecha de un día cerrado si el mes sigue abierto. Sin eso, la contadora no podría registrar en enero la depreciación del 31 de diciembre.

### 2. Arqueo

6. Se puede contar en cualquier momento, como control. Para **validar** (`cerrar_arqueo`), el día tiene que estar cerrado y el conteo, ser posterior al cierre.
7. Si un día quedó sin arqueo y ya hay operaciones del siguiente, la ventanilla no se bloquea: se avisa, y el arqueo siguiente abarca los dos días.

### 3. Pase a banco

8. **Destino por caja, configurable.** Cada caja de efectivo puede tener una cuenta de banco de destino, de su misma moneda. Sin destino, el arqueo se valida y no hay pase. Así lo que falta confirmar (ahorro y dólares) se configura, no se programa.
9. **En la misma transacción** que la validación: o quedan los dos o ninguno.
10. **Fecha: el día siguiente al cerrado.** Se registra al validar y, como el día anterior ya no admite nada, es el primer asiento del siguiente. Es la única operación que puede llevar fecha de mañana: hoy la base rechaza toda fecha futura (`operacion`, `asiento`), y la excepción se limita a este origen.
11. Consecuencias: el saldo final del día sigue mostrando el efectivo que se contó, y el día siguiente empieza con el pase y queda en 0,00. El efectivo del 31 de diciembre figura en caja en el balance y pasa al banco el 1 de enero. El periodo del día siguiente tiene que existir y estar abierto; si no, la validación lo dice y no se hace.
12. **Importe:** lo contado, sin pasar del saldo según libros. Si falta dinero, pasa lo contado y el faltante sigue a la vista como saldo de caja. Si sobra, pasa el saldo según libros y el sobrante queda en la justificación. Con importe 0 no se crea.
13. **Se avisa antes de validar:** «Pasan Bs X a <banco> con fecha <mañana> y la caja queda en Bs Y». El arqueo impreso muestra el pase.
14. **Ahorro:** se levanta la prohibición solo hacia el banco configurado como destino de esa caja. Los traspasos a mano con la caja de ahorro siguen rechazados. Cuenta prevista: `1110303`, que hay que activar.
15. **Anular el pase** devuelve el dinero a la caja, con los permisos de siempre y desde su fecha. El arqueo no se modifica.
16. Orden de bloqueos: plan, periodo, cajas por id. `cerrar_arqueo` hoy toma solo la caja: se corrige.

## Por confirmar con la contadora (22-dic)

- El ahorro, ¿a una cuenta de banco propia o a la misma? ¿Los dólares también? Sin respuesta, esas cajas quedan sin destino.
- Si el arqueo tiene faltante o sobrante, ¿a qué cuenta va la diferencia?
- ¿Se registra el número de la boleta cuando se hace el depósito?
- Después del sábado, ¿el asiento lleva fecha del domingo o del lunes? Sin respuesta: el día calendario siguiente.
- ¿Valida el arqueo la misma persona que cuenta, o tiene que hacerlo otra? Sin respuesta: puede ser la misma (DEC-10: la contadora cuenta y firma).

## Verificación

- Operación de cada tipo contra un día cerrado; reabrir antes y después de validar; validar sin cerrar el día o con un conteo anterior al cierre.
- Cuadrado, faltante, sobrante, cero, cierre repetido (un solo pase), sin destino, plan sin regla de traspaso, anulación.
- El pase es el primer asiento del día siguiente; 31 de diciembre con numeración anual; fin de mes con el periodo siguiente cerrado o inexistente.
- Una operación común con fecha futura se sigue rechazando.
- Caja = mayor en todos los casos; el resultado del mes no cambia.
- Concurrencia: cobro durante el cierre del día; dos cierres; validación contra traspaso a mano.
