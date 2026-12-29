# Plan: deuda de hojas a fin de año y plan de pagos

**Retirado el 28-dic-2026:** lo que se debe no es exigible ni se contabiliza (migración `20270212000000_hojas_tres_cuentas.sql`). Queda como historia.

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Origen | CEO, 22-dic, puntos 3b y 8 ([`fuentes/aclaraciones-ceo-2026-12-22.md`](fuentes/aclaraciones-ceo-2026-12-22.md)) |
| Rama | `feat/deuda-hojas`, migración `20270121100000_deuda_hojas.sql`, prueba `142_deuda_hojas` |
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

## Cómo se construye (23-dic, dirección técnica)

1. **Una función reconoce una gestión de un vehículo** (`reconocer_deuda_hojas`, solo CON): crea la deuda por cobrar en la cuenta de nivelaciones por cobrar (`1120103`), a nombre del titular, por lo que falta según `app.faltante_hojas` y al precio de esa gestión. El Haber son las cuentas y el reparto por fondo que usaría hoy la nivelación. Vale para nivelación de semanas y para la frecuencia anual de la volqueta.
2. **Enlace propio** `app.deuda_hojas` (vehículo, gestión, obligación, cantidad): una vigente por vehículo y gestión. Anular el asiento de la deuda libera la gestión.
3. **Fin de año:** `deudas_hojas_propuestas(gestión)` lista lo que falta con su importe, y marca lo que no se puede reconocer y por qué. La pantalla registra en tandas, con una clave por vehículo; repetir no duplica. Solo gestiones **terminadas**. Fecha del asiento: la elige la contadora, dentro de la gestión contable en que termina (31-dic por defecto) y en un periodo abierto.
4. **Cobro en ventanilla** de una gestión reconocida: sigue siendo la nivelación (o la anual) de siempre, con su recibo y su kardex, pero su asiento abona la cuenta por cobrar y la deuda queda saldada. No toca el ingreso. Anular el recibo devuelve la deuda.
5. **Pagos parciales:** solo Contabilidad, en Cuentas. Con un pago parcial, la ventanilla ya no nivela esa gestión y lo dice. Al llegar el saldo a cero, la gestión cuenta como nivelada (kardex, Canastón y bloqueo de venta). Una condonación también la deja al día; una anulación la vuelve a dejar pendiente.
6. **Seguir comprando** (`autorizar_compra_hojas`, `retirar_autorizacion_hojas`, solo CON): por vehículo, con motivo. Mientras esté vigente, las gestiones anteriores sin pagar no bloquean la venta. No cambia lo que se debe ni habilita el Canastón.
7. **Multas, cuota y Pro-Canastón no entran en esta deuda.** Las multas ya son deudas aparte; la cuota y el Pro-Canastón se cobran por su concepto (`plan-canaston.md`). La lista las muestra solo como información.
8. Sin comprobante impreso.

## Cómo quedó (23-dic)

Asientos:

| Caso | Debe | Haber |
|---|---|---|
| Reconocer (nivelación o semanas) | `1120103`, con persona y obligación | Cuentas de ingreso de la nivelación, repartidas por fondo |
| Reconocer (volqueta) | `1120104` | Cuentas de ingreso de la frecuencia anual |
| Cobro en ventanilla de la gestión reconocida | Caja | `1120103` o `1120104` |
| Pago parcial, condonación o anulación desde Cuentas | Los de siempre de Cuentas por cobrar | |

El asiento de la deuda es de tipo ajuste, con la fecha que se elige. El cobro es de tipo ingreso.

Decisiones tomadas al construir:

- `1120103` recibe hojas, radio móvil y camioneta; `1120104` solo la volqueta. Los dos códigos están fijos en `app.cuenta_deuda_hojas`.
- La deuda queda a nombre del titular actual (o del último). El recibo de ventanilla sale a nombre del deudor, aunque el vehículo se haya transferido.
- Solo se reconocen gestiones terminadas. Desde ese día su semana 52 ya no se vende, así que no hace falta otro control.
- Si cambia el precio o el faltante después de reconocer, la ventanilla no cobra: hay que anular el asiento de la deuda y reconocerla otra vez.
- Una deuda que se termina de pagar después de la fecha límite del Canastón cuenta como tarde, igual que una nivelación de ventanilla.
- Con autorización, la ventanilla de la volqueta ofrece la gestión en curso y deja volver a la más antigua.
- La volqueta autorizada paga la gestión en curso sin las anteriores; las anteriores siguen en orden entre ellas.
- **Volver a registrar una deuda anulada** va con fecha desde el día de la anulación hasta hoy, en una lista aparte («Correcciones de deudas anuladas»). La anulación ya descontó el ingreso en su fecha; con una fecha anterior, ese ingreso quedaría contado dos veces. Si se anuló el año pasado, la pantalla propone el 31-dic de ese año, para que el ingreso no caiga en el nuevo.
- **La autorización es del titular.** Se cierra sola cuando termina la titularidad (transferencia, corrección del titular o baja) y no revive si el vehículo vuelve a la misma persona.
- **Retirar la autorización vuelve a bloquear**, aunque ya haya comprado semanas de la gestión en curso.
- No se autoriza un vehículo con una gestión anterior sin datos: después de comprar ya no se pueden cargar.
- Una nivelación se puede anular aunque haya compras posteriores si la primera de ellas se hizo con una autorización vigente ese día; si no, no.
- Canastón: una deuda condonada cuenta siempre como regularizada tarde, aunque se haya condonado solo una parte. Si se pagó en Cuentas con otra modalidad, el vehículo sale «por revisar».
- Las rutas de Cuentas (cobrar, condonar, anular) bloquean el vehículo antes que la deuda, igual que la ventanilla: dos personas no la cobran a la vez ni se traban entre sí.

Límites:

- **Antes de usarlo en producción** `1120103` y `1120104` tienen que estar activas y marcadas como cuentas de deudas por cobrar. La migración no las crea.
- Los datos de demostración usan otro plan sin esas cuentas: allí la lista marca todo como «no se puede».
- La fecha va del fin de la gestión al 31-dic de ese año y necesita un periodo abierto. Una gestión antigua cuyo año no tiene periodo abierto (por ejemplo 2025) no se puede reconocer. No es un pendiente: el sistema empieza en 2026, sin deudas de años anteriores.
- Para 2026 recién se puede registrar desde el 28-dic.
- La ventanilla solo cobra el saldo completo; las partes se cobran en Cuentas.
- Anular un pago hecho en Cuentas después de haber comprado la gestión siguiente no se controla (el bloqueo solo actúa antes de la primera semana).
- En el reporte de ingresos, el cobro en ventanilla de una deuda reconocida figura como «deudas», no como servicio.
- Multas, cuota y Pro-Canastón son solo informativos (punto 7, que reemplaza la decisión 9).

Verificado (23-dic): 6230 pruebas de base, 374 unitarias, concurrencia propia y de cobro, frecuencias, obligaciones y Canastón, lint, tipos y build. Doce mutaciones de las reglas nuevas, todas detectadas. Con 610 vehículos la lista tarda 1,3 s y el Canastón 1,2 s. En el navegador (1366 y 390 px): 36 deudas en dos tandas con una rechazada por cambio de importe y reintentada, una corrección, retiro de autorización y el rol que solo mira. No verificado: lector de pantalla.
