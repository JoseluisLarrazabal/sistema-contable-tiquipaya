# Plan: anulación de recibos y arqueo de caja (ROL-02, ARQ-01 a 05)

| | |
|---|---|
| Fecha | 19-dic-2026 |
| Rama | `feat/arq-anulacion-arqueo` |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

## Anulación

1. **Quién y cuándo.** CON anula recibos de hoy, también los que hizo un auxiliar. ADM anula de cualquier fecha. AUX no anula. «Hoy» es la fecha de La Paz.
2. **Qué hace.** Crea la operación inversa con fecha de hoy y su asiento. El recibo original no se toca. Conserva quién lo creó, quién lo anuló y el motivo, que es obligatorio.
3. **Corregir** es anular y registrar de nuevo. No hay edición de un recibo.
4. Un cobro puede tener varios recibos (hojas y ahorro). Se anula uno, varios o el cobro completo, en una sola transacción.
5. La reimpresión de un recibo anulado sale con la marca «ANULADO».

## Arqueo

1. **Es un corte, no un bloqueo.** Se hace por caja. La ventanilla sigue cobrando; lo que se registre después entra en el corte siguiente.
2. Esperado = saldo de la caja en el momento del corte. Se calcula en la base, con la caja bloqueada.
3. Se cuenta por cortes (billetes y monedas). Contado − esperado = diferencia.
   - Bs: 200, 100, 50, 20, 10, 5, 2, 1, 0,50, 0,20 y 0,10.
   - USD: 100, 50, 20, 10, 5, 2 y 1 (contadora, 17-dic: todos los cortes).
4. **Cada conteo se guarda y no se modifica.** Con diferencia se puede recontar: el conteo anterior queda. Para cerrar con diferencia hay que escribir la justificación. El sistema no hace ajustes automáticos.
5. Nunca se suman cajas ni monedas.
6. El arqueo muestra lo movido por cada usuario desde el corte anterior (ARQ-04).
7. La contadora cuenta y firma. El ADM también puede hacer un arqueo de control. La impresión lleva tres firmas: contadora, delegado y fiscalizador.

## Dinero que ya hay en caja el primer día (ARQ-03)

Se registra como un ingreso, con un concepto propio («Saldo inicial de caja»), desde la pantalla de otros ingresos (OPE-01). Así la caja y la contabilidad cuadran desde el inicio, sin un mecanismo aparte. El primer arqueo lo confirma.

No hay apertura ni cierre diarios obligatorios: el saldo inicial de cada día es el final del anterior.

## Fuera de alcance

Reapertura de un arqueo (ARQ-06): un conteo nuevo la reemplaza. Medios de pago distintos del efectivo: llegan con BAN-01.

## Verificación

- pgTAP: permisos, día de La Paz, anulación doble, cobro completo, ahorro ya retirado, kardex liberado, asiento inverso; arqueo con y sin diferencia, recuento, conteo inmutable.
- Concurrencia: un cobro mientras se cierra un arqueo; dos anulaciones a la vez.
- Navegador: cobrar como AUX, anular como CON, contar con un faltante de Bs 20, recontar, cerrar e imprimir.
- Gates: `/code-review`, seguridad, Opus y UI.
