# Plan: pase automático de caja a banco al cerrar el arqueo (BAN-01, ARQ)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | Contadora, por Anett, 21-dic: «después de hacer el arqueo del día se crea un asiento contable de manera automática para pasar a la cuenta de banco e inician el saldo con 0,00». El CEO dijo lo mismo ese día: todo el efectivo va al banco a la mañana siguiente y la caja empieza en cero |
| Reemplaza | «No se implementa un traslado incondicional» (17-dic) y la decisión 6 de [`plan-ahorro-cambio-bancos.md`](plan-ahorro-cambio-bancos.md) en lo que toca al ahorro |
| Rama | `feat/cierre-a-banco`, cuando se libere una de las tres activas |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

## Diseño

1. **Destino por caja, configurable.** Cada caja de efectivo puede tener una cuenta de banco de destino, de su misma moneda. Con destino, cerrar el arqueo registra el traspaso y su asiento; sin destino, el arqueo cierra como hoy. Así la respuesta que falta (ahorro y dólares) se resuelve configurando, no programando.
2. **En la misma transacción** que el cierre: o quedan los dos o ninguno. Si el traspaso no se puede registrar, el cierre falla y dice por qué.
3. **Importe:** lo contado, sin pasar del saldo según libros.
   - Si cuadra, la caja queda en 0,00.
   - Si **falta** dinero, pasa lo contado y el faltante sigue a la vista como saldo de caja. El sistema no manda al banco un dinero que no existe.
   - Si **sobra**, pasa el saldo según libros y el sobrante queda en la justificación del arqueo.
   - Lo cobrado después del conteo no pasa: entra en el arqueo siguiente.
4. **Se avisa antes de cerrar:** «Al cerrar pasan Bs X a <banco> y la caja queda en Bs Y». El arqueo impreso muestra el traspaso.
5. **Fecha:** la del cierre. La glosa identifica el arqueo.
6. **Ahorro:** se levanta la prohibición solo hacia el banco configurado como destino de esa caja. Los traspasos a mano con la caja de ahorro siguen rechazados. Cuenta prevista: `1110303`, que hay que activar.
7. **Anular el traspaso** devuelve el dinero a la caja, con los permisos de siempre. El arqueo no se modifica.
8. Con importe 0 no se crea traspaso.
9. Orden de bloqueos: plan, periodo, cajas por id. `cerrar_arqueo` hoy toma solo la caja: se corrige el orden.

## Por confirmar con la contadora (22-dic)

- El ahorro, ¿a una cuenta de banco propia o a la misma? ¿Los dólares también? Sin respuesta, esas cajas quedan sin destino.
- Si el arqueo tiene faltante o sobrante, ¿a qué cuenta va la diferencia?
- El asiento sale la noche del arqueo y el depósito es a la mañana siguiente: ¿se registra el número de la boleta? Sin eso, el libro dice que el dinero está en el banco sin que nadie lo haya confirmado. El plan tiene `1110501` (efectivo y depósitos en tránsito) para ese intervalo.

## Verificación

- Cuadrado, faltante, sobrante, cero, ventas después del conteo, dos arqueos el mismo día, cierre repetido (un solo traspaso), sin destino, plan sin regla de traspaso, anulación.
- Caja = mayor en todos los casos; el resultado del mes no cambia.
- Concurrencia: cobro durante el cierre; dos cierres; cierre contra traspaso a mano.
