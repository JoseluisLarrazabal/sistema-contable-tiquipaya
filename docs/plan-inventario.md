# Plan: inventario y venta de materiales (INV-01, AUX-04/05)

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Historias | INV-01 (SIS-16), AUX-04/05 (SIS-20): 6 puntos |
| Rama | `feat/inventario`, migración `20270109100000_inventario.sql`, prueba `125_inventario` |
| Decide | Dirección técnica, con potestad delegada por el CTO. La contadora confirma el método en DEC-07 (SIS-123): se construye con promedio ponderado móvil, que es lo propuesto |
| Fuera | Stock mínimo, conteo físico y mermas (INV-03), reporte valorizado (INV-02), ventas al crédito y en dólares |

## Objetivo

La auxiliar vende panters, letreros y demás con el precio puesto solo, y no puede vender lo que no hay. La contadora compra al contado o al crédito, y sabe cuántas unidades quedan y cuánto valen. **Ese valor es el saldo de la cuenta de inventario en el mayor.**

## Decisiones

1. **Un artículo es un concepto** de naturaleza `material`. Reutiliza precio con vigencia, roles, fondo, serie y reglas. No hay tabla de precios aparte.
2. **Existencias:** `app.existencia` (artículo, cantidad, valor en Bs), que es la fila que se bloquea; `app.inventario_movimiento` (inmutable: artículo, clase, cantidad, valor, saldo de cantidad y valor, operación o asiento). La existencia siempre es la suma de sus movimientos.
3. **Promedio móvil por valor, no por costo unitario redondeado.** Al salir `q` de `n` unidades que valen `V`: sale `round(V × q ÷ n, 2)`, y la última salida se lleva todo `V`. Así, con existencia cero, el valor es cero. Ejemplo del backlog: 10 a Bs 20 y 10 a Bs 26 dan Bs 23; al vender 1 quedan 19 por Bs 437.
4. El asiento toma ese valor exacto: `operacion_linea` gana el importe del costo en Bs y el motor lo usa si está; si no, sigue con `cantidad × costo_unitario`.
5. **Un solo punto de entrada:** un trigger al insertar líneas de un concepto `material` calcula costo y movimiento. Ninguna función puede vender o comprar sin pasar por ahí. El costo no se recibe de quien llama.
6. **Compra al contado:** operación de salida con un artículo por línea (cantidad e importe total de la línea). Regla de salida: Debe inventario, Haber caja. Un artículo nunca se compra por Egresos genérico.
7. **Compra al crédito:** nace la deuda por pagar y entra la existencia en la misma transacción. Debe las cuentas de inventario, Haber la deuda. Fuera de esta función, inventario sigue prohibido como contrapartida de una deuda.
8. **Existencia inicial:** cantidad y valor contra una cuenta que elige la contadora, una sola vez por artículo y solo si no tiene movimientos. CTB-03 debe usar esto mismo y no cargarla de nuevo.
9. **Venta:** un recibo con uno o más artículos. Entra `{artículo, cantidad}` y el total que vio la pantalla; si el precio cambió, se rechaza. Socio o vehículo, opcional. Con fecha de hoy, en Bs.
10. **Anular una venta** devuelve cantidad y valor con los que salió. **Anular una compra** exige que queden las unidades y que el valor restante no quede negativo, ni distinto de cero con cantidad cero; si no, se rechaza y se explica.
11. **Orden de bloqueos** (el de `plan-motor-contable.md`): clave → cierre y plan → periodo → cajas → deudas → existencias por id → series → `AS`. Dos ventas a la vez de la última unidad: una se rechaza.
12. **Permisos:** AUX vende artículos que tengan precio y la habiliten; no compra, ni ve costos ni valores. CON y ADM compran, cargan la existencia inicial y ven todo.
13. **Invariante:** para cada cuenta de inventario, suma del valor de sus artículos = saldo del mayor. Por eso esa cuenta no se usa a mano, en deudas ni en egresos. Con plan sin activar no se compra ni se vende.

## Pantallas

- `/vender` (reemplaza «Pronto» en el menú): artículos con precio y cuántos quedan, cantidad, total grande, cobrar, recibo.
- `/materiales`: existencias y valor, comprar (contado o crédito), existencia inicial, movimientos por artículo.
- Crear un artículo: código, nombre, fondo, precio y cuentas (inventario, venta, costo) en un solo formulario, sin armar reglas a mano. En el plan modelo: panters `1130101`, `4140101`, `5110101`; letreros `1130102`, `4140102`, `5110102`.

## Verificación

- pgTAP: el ejemplo del promedio, residuos de centavos hasta agotar, anulación de venta y compra en todos los órdenes, permisos, otra organización, plan sin activar, periodo cerrado y día en precierre, compra al crédito y su pago, invariante 13 después de cada caso.
- Concurrencia: última unidad, compra y venta a la vez, venta y anulación, venta y precierre.
- Navegador a 1366 y 390 px, teclado incluido.

## Al integrar con otras ramas (hecho el 22-dic sobre `main` con asiento manual y roles)

- **Roles:** clasificar las funciones nuevas. Delegado y fiscalizadores ven existencias; nadie más que auxiliar, contadora y QUIVO vende o compra.
- **Asiento manual:** `app.cuenta_reservada` debe incluir las cuentas de inventario en uso.

## Cómo quedó (22-dic-2026)

Lo que se apartó de las decisiones o las precisa:

- **Bloqueos (11):** la venta y la compra al contado toman el número de la serie `MV` antes que la existencia, porque la operación se inserta antes que sus líneas; `anular_recibos` hace lo mismo (series y después existencias por id). La compra al crédito, la anulación de su deuda, la existencia inicial y su anulación toman la existencia antes que su serie (`CXP`, `AS`). Todas bloquean las existencias por id. Lo prueba `concurrencia_inventario.sh`.
- **«Un artículo» es un material con existencia.** Los conceptos `material` creados antes a mano siguen como estaban: ninguna pantalla los vende ni los compra.
- **Invariante 13:** lo exige un disparador diferido sobre `asiento_linea` y `inventario_movimiento`, así que cubre asiento manual, egresos, deudas, reversiones y reglas mal armadas.
- **Última unidad (3):** no hace falta un caso aparte; `round(V × n ÷ n, 2)` ya es `V`.
- **Crear un artículo:** solo CON, porque pone precio. Comprar y cargar existencia inicial: CON y ADM. Vender: AUX, CON y ADM. VEN y FIS ven existencias y movimientos, con su costo, sin botones de acción; SEC, nada; AUX, sin costos.
- **Compra al contado y existencia inicial** llevan la fecha de hoy. La compra al contado usa la serie `MV` y no tiene comprobante impreso.
- **La existencia inicial se anula** (`anular_existencia_inicial`) con motivo, desde los movimientos del artículo, si no hay compras ni ventas vivas posteriores; después se puede cargar de nuevo. CON y ADM, de cualquier día (como el resto de anulaciones desde los roles).
- **Funciones existentes cambiadas por texto** (sin redefinirlas ni tocar sus guardas): `app.registrar_operacion`, `app.operacion_hija_validar`, `app.generar_asiento`, `public.guardar_tarifa` (en un material solo las ventas impiden reescribir el precio), `public.anular_recibos` (bloquea las existencias), `public.anular_asiento_obligacion` y `public.imprimir_recibos` (acepta ventas y devuelve `lineas`).
- **Cuenta de inventario:** el alta exige una cuenta sin usar: sin líneas en el libro y sin operaciones pendientes que irían a ella, salvo que ya sea de otro artículo. Saldo cero no alcanza, porque anular después un recibo viejo de esa cuenta dejaría un asiento pendiente para siempre y el mes no cerraría. Después, entre las operaciones, solo la mueven las compras y ventas de sus artículos: una regla que la toque sin mover stock deja esa operación pendiente con su motivo, sin frenar el resto del lote. No puede ser la de una caja ni de un banco. El asiento manual la admite solo como [asiento extraordinario](plan-asiento-manual.md#asientos-extraordinarios-cto-28-dic-2026), con alerta (`app.cuenta_reservada`), y ese importe no mueve las existencias.
- **Fondo:** las líneas de venta y de costo de la regla llevan siempre `fondo`, así que un fondo que se ponga después en el concepto vale en las ventas siguientes. En la existencia inicial, con cuenta de ingreso o de gasto el fondo es obligatorio.
- **AUX** reimprime solo las ventas de material que registró.
- **Artículo inactivo:** no se vende, no se compra ni recibe existencia inicial.
- **La cuenta del artículo no se cambia.** Tampoco cambia de código entre planes ([`plan-cambio-plan.md`](plan-cambio-plan.md)).
- **Caja:** vender y comprar usan la caja de ingresos en Bs, buscada en un solo sitio (`app.inventario_abrir`). Cuando haya varias cajas por tipo y moneda hay que cambiarlo junto con los demás cobros.
- **Lectura propia `ventas_de_hoy`:** `ingresos_de_hoy` solo lista entradas con detalle de pagador y una venta no lo lleva, así que las ventas tampoco aparecen en «Otros ingresos».

**Por confirmar con la contadora:** anular una compra vieja después de vender puede dejar un costo unitario fuera de rango. Ejemplo: se compran 10 unidades a Bs 1 cada una y después 10 a Bs 100 cada una, se venden 9 y se anula la primera compra: queda 1 unidad a Bs 545,50. El comportamiento no se cambió.

Pendiente: el cierre de gestión (CTB-05) no puede saldar cuentas de inventario.

## Ajuste de valor (INV-04, SIS-223, 25-dic)

El CEO pide, entre los ajustes de inventario, «ajustes de valoración». Migración `20270206970000_inventario_valoracion.sql`, prueba 199. Se usa cuando la cantidad está bien y el valor no: costo mal cargado o pérdida de valor.

- **Dónde:** Materiales, «Contar y ajustar», «El costo». Contabilidad y Administración.
- **Qué se escribe:** el valor total correcto. La pantalla dice cuánto sube o baja y cuánto queda cada unidad. Motivo, respaldo, cuenta y fondo, como en el conteo.
- **Asiento:** si baja, Debe la cuenta de gasto y Haber inventario; si sube, Debe inventario y Haber la cuenta de ingreso.
- **Lo ya vendido no cambia:** el costo nuevo vale desde ese momento.
- **No puede quedar en cero:** para dar de baja unidades se usa el conteo.
- **Se anula** como un ajuste por conteo, si es el último movimiento del artículo.
- **Una compra anterior al ajuste de valor no se puede anular** mientras ese ajuste siga en pie: el valor corregido se repartiría entre las unidades que quedan. Primero se anula el ajuste; si ya hubo movimientos después, se corrige con un conteo. Una venta sí se anula.
- **Si el valor o las unidades cambiaron** mientras se escribía, se rechaza y pide revisar.

## Unidad, stock y stock mínimo (CTO, 28-dic)

- La lista dice Unidad, Stock, Stock mínimo, Costo por unidad, Precio de venta y Costo del stock. «Unidades», «Valor Bs» y «Precio Bs» no se entendían.
- `app.existencia.unidad` solo describe en qué se cuenta (lista cerrada). El stock sigue entero y ningún cálculo la usa. Lo ya creado queda en «Unidad».
- La unidad y el mínimo se ponen al crear el artículo (Contabilidad) y se cambian desde su detalle (Contabilidad y Administración), con `guardar_minimo`. Comprar, existencia inicial, contar y vender muestran la unidad: la cantidad y el precio son por ella.
- Al crear un artículo, cada lista empieza por las cuentas de su grupo (`11301`, `41401`, `51101`); otra se busca por código o nombre. Antes salían las ocho primeras de la clase, y en ingresos eran las de hojas de ruta.
