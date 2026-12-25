# Respuestas de la contadora del 22-dic por la tarde (SIS-175, por medio de Anett)

Lo que dijo el CEO el mismo día está en `aclaraciones-ceo-2026-12-22.md` y prevalecía. Desde el 24-dic vale lo más reciente ([regla](respuestas-contadora-2026-12-24.md)).

| Tema | Respuesta | Qué se hace |
|---|---|---|
| Días de atención | De lunes a viernes, más los feriados nacionales | El pase a banco salta sábado, domingo y feriados (`feat/reglas-hojas`) |
| Volqueta sin pagar | No puede trabajar. No hay fecha límite en el año | Ya es así: la gestión figura como debida |
| Asiento de fin de año por hojas debidas | Entran también quienes dejaron de trabajar y quienes están en plazo. Lo hace la contadora en el libro diario | Se mantiene `plan-deuda-hojas.md`: el sistema calcula y ella lo registra |
| Plan de pagos | Es excepcional, se acuerda fuera del sistema con el delegado y se cancela de a poco | El CEO admite la excepción y el sistema bloquea la venta. Alcance mínimo: la contadora autoriza a seguir comprando, con motivo |
| Traspasos entre fondos (SIS-166) | Los define la contadora y avisa al delegado. Se imprime y firman el delegado y el responsable de caja | No se pide autorización en el sistema. Falta definir el asiento |

## Tarifario cerrado (22-dic, noche)

| Concepto | Precio | Cobro | Quién paga |
|---|---|---|---|
| Hoja de ruta | Bs 90 | Por semana | Líneas de trufis |
| Radiomóvil | Bs 54 | Por semana, 52 obligatorias | Radiomóvil |
| Camioneta | Bs 70 | Por semana, 52 obligatorias (Bs 3.640 al año); de a una o juntando las del mes | Camioneta, sin Canastón |
| Volqueta | Bs 2.000 | Un solo pago al año, obligatorio | Volqueta, sin Canastón |
| Cuota sindical | Bs 60 | Al año, obligatoria | Todos los socios, una vez por socio |
| Pro-Canastón | Bs 140 | Al año | Solo hoja de ruta y radiomóvil, una vez por socio |

- La camioneta en Bs 3.640 la confirmó el CTO; Anett había escrito 840.
- Para recibir el Canastón, hoja de ruta y radiomóvil deben además tener pagadas sus multas. Una multa solo cuenta si está registrada como deuda.
- Los precios se cargan con fecha desde el 1-ene-2026: el sistema empieza como nuevo y no trae deudas de años anteriores (CTO).
- El delegado y la secretaria de ahorro llevan una caja cada uno: son seis cajas ([`../plan-cajas-por-responsable.md`](../plan-cajas-por-responsable.md)).

## Asientos a mano y arqueo impreso (22-dic, 21:22)

| Tema | Respuesta | Qué se hace |
|---|---|---|
| Asientos que la contadora hace a mano | Casos específicos. Ejemplo: un socio debe un año o más y ella registra un asiento por gestión con el total (multas, nivelación y lo demás) | [`../plan-deuda-hojas.md`](../plan-deuda-hojas.md), SIS-178 |
| Comprobante impreso del asiento manual | No se imprime | No se construye |
| Arqueo diario y de ahorro | Se imprime en carta y firman el delegado y quien está a cargo de la caja | Ya sale así. Anett tiene un ejemplo en una de sus tareas; no se encontró en Linear ni en el repositorio y se le pidió |
| Delegado a cargo de una caja | Muy raro, pero posible | Falta saber quién firma entonces como supervisor |

**Sin resolver:** la regla de 12 con semanas atrasadas, el vehículo nuevo a mitad de año, la compra anulada con ventas posteriores y los dos puntos de arriba.

## PR de Anett del 22-dic, revisados por el chairman

| PR | Resultado |
|---|---|
| #57 ahorro fuera de plazo (SIS-164) | Sigue: actualizar con `main`, migración `20270112…`, prueba 128 y no quitar a la auxiliar el ahorro sin hoja |
| #58 ticket de 80 mm (SIS-23) | En espera: la L3310 no usa rollo y falta saber si hay otra impresora |
| #59 ajustes de caja, #61 entrega de efectivo | No se unen: guardan una fila que no mueve la caja ni el libro. Lo cubren el cierre del día y las cajas por responsable (SIS-177) |
| #60 traspasos entre fondos (SIS-166) | En espera: falta el asiento |
