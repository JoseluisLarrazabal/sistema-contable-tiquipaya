# Plan: lista del 28 y 29-dic, lo que falta (31-dic-2026)

| | |
|---|---|
| Pedido | CTO y CEO, 31-dic. El CEO contesta punto por punto; el CTO avisa cuando estén los diez |
| Estado | **En curso.** Los diez aprobados por el CEO y el CTO (31-dic) |
| Fuera | Quitar radiomóviles y volquetas de las categorías (CTO, 31-dic) |

## Contestados

1. **Compra del activo.** «Nuevo activo» deja de pedir número y año del asiento. Pide concepto, moneda, caja o banco, proveedor, respaldo y glosa, y registra el activo, el egreso y su asiento. Lo comprado antes del sistema se marca con una casilla y no mueve dinero. Al guardar se crea la subcuenta de movimiento de ese activo (CEO).
2. **Categoría solo en hoja de ruta.** En las otras modalidades el campo no sale y el sistema pone la categoría de esa modalidad, con la afiliación del titular. Configuración y el filtro del Kardex también dicen «Categoría» y no «Línea».
3. **Concepto nuevo:** «Monto fijo (opcional)» en «Otro…» y en Configuración. Vacío es monto libre.
4. **Filtro por tipo de material** (CEO; reemplaza al botón de Excel), en Materiales, en su impresión y en Vender material. El tipo se guarda en cada artículo. Propuestos, sin confirmar: letrero grande, letrero pequeño, otros letreros, panter grande, panter pequeño, libreta y logo.
5. **Activos.** Categorías en grupos: terrenos, edificaciones, obras complementarias y en curso, bienes de uso y otros, e intangibles.
   - Vida útil del D.S. 24051 en todo lo que tenga fila en su tabla (CEO y CTO). Donde la categoría mezcla bienes (`1230301`, `1230302`, `1230804`, `1230806`), el alta pregunta qué bien es y llena los años; la lista ya está en `src/lib/activos.ts`. Lo que la tabla no trae (software, otros intangibles) queda en blanco, para escribirlo a mano.
   - Correlación (CEO): subcuenta propia del activo, cuenta de gasto de su categoría y subcuenta propia de depreciación acumulada, con el mismo número en las dos subcuentas.
   - Falta el fondo que paga la depreciación de cada categoría: lo elige la contadora en Configuración.
6. **Ajuste desde el arqueo** (CEO: correcto). Motivo, respaldo y «Registrar el ajuste» al cerrar con diferencia. Solo Contabilidad y Administración.
7. **Arqueo con el día anterior sin cerrar (corrección aprobada, 31-dic).** El CEO describe algo distinto del diagnóstico anterior: el arqueo salía como reconteo de ayer y no dejaba pasar a hoy. En el código hay dos causas: `arqueo_datos` ofrece como pendiente el conteo sin cerrar de otro día, y con un precierre abierto `registrar_conteo` anota todo conteo en esa fecha y pide motivo. Sin ver la captura no se sabe cuál fue: se corrigen las dos.
   - El arqueo abre en el día de hoy, sin motivo. Lo pendiente de ayer sale en un aviso con su botón. Son dos arqueos y ninguno reemplaza al otro.
   - Lo cobrado en días anteriores sin cerrar va en su propia línea.
   - El cierre sigue en orden: un precierre de ayer se termina o se reabre antes de cerrar hoy.
8. **Traspasos** (CEO: correcto) solo entre banco y caja; lo de caja a caja (entrega de efectivo, cambio de dólares) en un botón aparte, «Entre cajas».
9. **Bancos en reportes** (CEO: «okay»). Los bancos entran en «Ingresos y egresos», con su total separado del efectivo. En Reportes se elige **una caja o un banco, o todas** (CEO, 31-dic): una lista en lugar de las casillas, sin combinaciones. Reemplaza a marcar varias (#192).
   - **También en el Kardex** (CEO, 31-dic: «lo mismo se debería tener en kardex»). Se toma como Kardex de ahorros, el único con dinero por caja: una caja de ahorro o todas. Falta que el CEO confirme si también lo quiere en el Kardex de hojas, que no tiene caja.
10. **Ahorro habitual en Cobrar** (CEO: correcto). Se propone, se guarda y se quita ahí; desaparece la pestaña de Ahorros y se sigue viendo en la ficha del vehículo. «Responsables y sus cajas» pasa a Configuración, Cajas.

## Después de los diez

- **Quitar a la auxiliar la «Caja especial de ahorros Secretaria»** (`AHO-SEC`; CTO, 31-dic: «no es de la auxiliar, hay que quitarla»). Es una asignación en `app.caja_usuario`. Mirar antes quién la cuenta y la cierra.
