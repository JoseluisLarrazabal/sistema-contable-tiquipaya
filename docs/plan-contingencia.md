# Contingencia: recibos del talonario (CNT-01)

| | |
|---|---|
| Fecha | 23-dic-2026 |
| Historia | CNT-01 (SIS-46) |
| Estado | Construido en `feat/contingencia`. Migración `20270124100000`, prueba `151` |

## Qué resuelve

Si se cae internet o el sistema, la ventanilla cobra con un talonario impreso y numerado. Cuando vuelve, Contabilidad registra cada recibo en **Cajas y arqueo › Contingencia**: elige la fecha del recibo y quién cobró, escribe el número del papel y usa la misma pantalla de cobro de siempre.

## Cómo funciona

- El registro llama a las mismas funciones de cobro (hojas, frecuencias, nivelación, otros ingresos, material y ahorro). Durante esa llamada, «hoy» es la fecha del recibo y la caja es la de quien cobró. Por eso las semanas, los precios, el asiento y el arqueo salen como si se hubiera cobrado ese día.
- Cada operación guarda la marca de contingencia y el número del talonario. El recibo del sistema recibe además su número correlativo normal: el talonario es la serie del papel y el correlativo, la del sistema.
- Un número del talonario se registra una sola vez (0012 y 12 son el mismo). Si se anula, se puede volver a registrar bien.
- Queda en la bitácora: número, fecha, recibos, caja, quién cobró y quién registró.
- Solo Contabilidad y Administración registran. El delegado y fiscalización ven la lista.

## Límites

- **El día tiene que estar abierto.** Con el precierre o el cierre hecho, no entra. Si hubo corte, primero se registran los papeles y después se cierra.
- Un recibo del talonario es un solo cobro: las hojas de un vehículo con su ahorro, o un ingreso, o una venta. Si en el papel se juntan dos cosas distintas, la segunda no entra con el mismo número. Al usar el talonario, un papel por cobro.
- Los egresos no entran por aquí: se registran cuando vuelve el sistema, con la fecha de ese día.
- «Otros ingresos» y «Material» muestran el precio de hoy. Si cambió desde el corte, la base rechaza el cobro. Las hojas y frecuencias sí muestran el de su fecha.
- Las listas «Últimos cobros» y «de hoy» de esas pantallas siguen siendo las de hoy; lo registrado se ve en Contingencia y en la caja de la fecha.

## Falta del sindicato

Imprimir el talonario: numerado, con copia, y con fecha, placa, nombre, concepto, importe y quién cobra.
