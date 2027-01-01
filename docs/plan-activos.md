# Activos fijos: depreciación, mejoras, reclasificación, deterioro, venta y baja (ACT-02, ACT-03)

**Estado:** construido el 24-dic-2026. Migración `20270206300000_activos_depreciacion`, prueba 185, `supabase/tests/concurrencia_activos.sh`. Va sobre el registro de ACT-01 (migración `20270124200000`, prueba 132). Las reglas del CEO del 26-dic ([`plan-activos-reglas-ceo.md`](plan-activos-reglas-ceo.md)) agregan las migraciones `20270207300000` y `20270207400000`, pruebas 204 y 205, y la etapa 3 (mejoras, reclasificación y deterioro, 27-dic) la migración `20270209600000_activos_mejoras`, prueba 221.

## Cómo se usa

1. **Una vez, en «Configuración», «Categorías y vida útil de los activos»:** cada categoría lleva su vida útil, la cuenta del activo, la del gasto, la de la depreciación acumulada y el fondo que paga el gasto. Una categoría por cuenta: si dos edificios van a cuentas distintas, son dos categorías. Las del plan modelo ya vienen creadas con sus cuentas (11 que se deprecian, 3 terrenos y obras en curso), sin vida útil ni fondo: mientras falten dicen «Falta completar» y su depreciación no se registra. Abajo se eligen las cuentas de ganancia y pérdida por la venta o la baja, y las dos del deterioro (gasto y deterioro acumulado; en el plan modelo, `6410105` y `1240201`). No vienen elegidas.
   **Nuevo activo registra la compra** (31-dic): concepto «Compra de activo fijo», caja o banco (de ahí la moneda), proveedor, respaldo y glosa. Al guardar quedan a la vez el activo, el egreso con su comprobante y el asiento (Debe la subcuenta del activo, Haber la caja o el banco). No se pide el número de asiento. La ficha muestra el comprobante, se reimprime y la compra se anula desde ahí, desde «Egresos» o desde «Cajas».
2. **Activos que ya están en los libros** (comprados antes o a crédito): en el alta se marca la casilla; no sale dinero ni se hace asiento, y ahí se escribe lo ya depreciado y hasta qué mes. El cálculo sigue desde el siguiente. El costo y lo depreciado también tienen que estar en los saldos de apertura.
   En la ficha van además, los tres opcionales: **disponible para usarse desde** (vacío = la fecha de compra; puede ser futura, para lo comprado que todavía no se usa), **valor residual** (vacío = 0) y **vida útil propia** (vacía = la de su categoría). La tasa anual se muestra calculada y el método es línea recta.
3. **Depreciación:** «Contabilidad», «Activos fijos», «Depreciación». Se elige el fin de mes, el sistema muestra el cálculo activo por activo y Contabilidad lo registra. Se puede registrar mes a mes o el año entero de una vez: el total es el mismo.
4. **Venta:** se cobra en «Otros ingresos» con un concepto que vaya a la cuenta de ganancia. Después, en la ficha del activo, «Venta o baja», se elige ese recibo. **Baja sin venta:** lo mismo, sin recibo.
5. **Mejora, reclasificación y deterioro:** en la ficha del activo, cada una con fecha, motivo, historial y anulación.
   - **Mejora:** se anota el número del asiento que pagó la obra (el egreso o la compra) y el importe que suma al costo. Toma la fecha de ese asiento y otro del mismo día pasa el importe a la subcuenta del activo, sin cambiar el saldo de la cuenta. Se puede escribir una vida útil más larga.
   - **Reclasificación:** se elige la categoría nueva. El caso común es la obra en curso que pasa a edificación; empieza a depreciarse ese mes, o desde la fecha de disponibilidad que se escriba.
   - **Deterioro:** importe en que el bien vale menos. Se revierte solo anulando el registro.
6. **Reporte:** costo (con las mejoras aparte), depreciación del año, acumulada, deterioro, valor neto, residual y vida útil que aplica a la fecha que se pida, los movimientos del año y la comparación contra los libros por cuenta. Se imprime o baja en Excel.

## Reglas

- **Terrenos (`12301…`) y obras en curso (`1230303`) no se deprecian.** Lo decide la cuenta del activo, no el nombre de la categoría.
- **Cada categoría lleva su cuenta del activo y su propia depreciación acumulada.** La cuenta del gasto sí se repite.
- **Sin vida útil no se calcula** ni se puede dar de baja un activo con meses pendientes.
- **Línea recta sobre el costo menos el valor residual**, por meses. El mes en que quedó disponible cuenta entero. Bs 8.000 a 4 años son 2.000 al año; Bs 6.000 a 5 años son 100 al mes.
- **Nunca dos veces el mismo mes ni más que el costo menos el residual** (tampoco lo depreciado antes del sistema). El saldo por depreciar se reparte entre los meses que quedan; el último se lleva los centavos.
- **Cambiar la vida útil o el residual** vale hacia adelante. Lo ya registrado no se toca. En la ficha de un activo con depreciación registrada, y en una categoría con depreciación registrada, pide motivo y queda en la bitácora y en el historial de cada activo afectado.
- **Con activos (no dados de baja) una categoría no cambia «se deprecia»**, ni en un sentido ni en el otro; la que no se deprecia tampoco cambia su cuenta del activo. Sin activos, libre.
- **Un terreno u obra comprado contra su cuenta no sale de su categoría** por la ficha: si el asiento de compra enlazado carga esa cuenta, ni se quita ese asiento ni se cambia la categoría: se hace con «Reclasificar». Lo mal anotado contra otra cuenta, o sin asiento, se corrige en la ficha.
- **Con depreciación registrada siempre queda una vida útil**, propia o de la categoría. **Terminado de depreciar**, el residual y la vida propia no se cambian.
- **Primero la gestión anterior:** mientras no esté cerrada y le quede depreciación por registrar (o activos sin vida útil), no se registra el año nuevo, aunque diciembre esté cerrado como mes.
- **Un año no se envía a revisión con depreciación pendiente** ni con activos sin vida útil. Lo que solo se controla va en una categoría que no se deprecia.
- **Asiento de la depreciación:** Debe gasto (con su fondo), Haber depreciación acumulada, con fecha del último día del mes. El del 31-dic queda marcado como ajuste de cierre.
- **Asiento de la venta o la baja:** Debe depreciación acumulada, Haber costo. El valor neto es costo menos lo depreciado: el residual no se deprecia, pero sí se da de baja. Lo que el activo todavía valía se descuenta de lo cobrado, y lo que no alcanza es pérdida. Ejemplo: vale 5.833,33 y se cobran 7.000, la ganancia es 1.166,67.
- **La venta y su recibo son del mismo año.** Si no, la ganancia quedaría repartida en dos.
- **En el flujo de efectivo**, lo cobrado por la venta es inversión.
- **Antes de dar de baja** se registra la depreciación hasta el mes anterior.
- **Con depreciación registrada** no se cambian la categoría, la compra, la disponibilidad, el costo ni lo ya depreciado. Para corregirlos se anula antes la depreciación; al volver a calcular se usan la vida útil y el residual actuales.
- **Anular** hace el asiento contrario con la misma fecha, si el mes sigue abierto. Primero la depreciación más reciente. El recibo de una venta no se anula mientras la baja esté vigente.
- **Un activo que nunca estuvo en los libros** se puede dar de baja sin asiento.
- Registran Contabilidad y Administración; el delegado y los fiscalizadores consultan.

### Mejoras, reclasificación y deterioro

- **La cuota cambia solo hacia adelante:** (costo + mejoras − residual − depreciado − deterioro) entre los meses que quedan. Antes de registrar un movimiento, la depreciación tiene que estar al día hasta el mes anterior y sin nada de su mes en adelante.
- **Orden:** un movimiento no lleva fecha anterior a otro del mismo activo. Se anula primero el último, y antes la depreciación que lo contó. Una depreciación que un movimiento posterior ya contó no se anula antes que él.
- **Sin fechas en meses cerrados**, ni para registrar ni para anular (también la mejora, que no tiene asiento propio).
- **Mejora o reparación:** la mejora suma al costo; la reparación es gasto y no se anota en el activo. El criterio lo da la contadora.
- **La mejora no duplica:** el asiento tiene que haber cargado la cuenta del activo, y no se puede anotar más de lo que cargó menos lo ya anotado en fichas (como compra) y en otras mejoras. Mientras la mejora esté vigente, ese asiento no se anula. Un activo que ya cumplió su vida útil pide la vida nueva.
- **Reclasificación:** Debe la cuenta nueva y Haber la anterior por el costo con mejoras; la depreciación acumulada pasa igual entre sus cuentas. El deterioro no se mueve (cuenta única). Con depreciación no pasa a una categoría que no se deprecia.
- **Deterioro:** Debe gasto por deterioro (con el fondo de la categoría), Haber deterioro acumulado. No pasa del valor neto menos el residual. Con deterioro vigente no se cambia la cuenta del acumulado.
- **Con movimientos vigentes** quedan fijos en la ficha la categoría, las fechas, el costo de compra y lo depreciado antes del sistema, y las cuentas de las categorías involucradas.
- **Venta o baja:** sale también el deterioro acumulado, y la ganancia o pérdida se calcula contra el valor neto de ambos.

## Decisiones del equipo técnico (24-dic)

- El método y el fondo los confirma la contadora. Las vidas útiles iniciales son las del D.S. 24051 (CTO, 28-dic) y ella puede cambiarlas. En el plan modelo `4310102` y `6410106` (ganancia y pérdida) y las cuentas de activos quedan encendidas desde la migración `20270207300000`; la `20270210350000` las eligió para la venta y la baja, y `6410105` y `1240201` para el deterioro, solo donde nadie había elegido.
- El dinero de la venta entra por un recibo normal para que la caja y el arqueo no cambien.

## Compra, subcuentas y vida útil (31-dic, puntos 1 y 5)

Migraciones `20270307100000_activos_subcuentas` y `20270307200000_activos_compra`; pruebas 253 (compra), 254 (anulación) y 255 (subcuentas); casos (e) y (f) de `concurrencia_activos.sh`.

**Subcuentas**

- Es el mismo mecanismo de socios y vehículos con un tercer titular: `asiento_linea.activo_id`. Una línea no lleva a la vez activo y persona u obligación.
- El número de la subcuenta es el del código del activo (`AF-0002` es `…-0002`), igual en la cuenta del activo, en la acumulada y en el deterioro acumulado, y se conserva al reclasificar. El gasto de depreciación es compartido.
- Una cuenta «tiene subcuentas de activos» cuando ya tiene alguna línea con activo. Los asientos manuales no exigen ni pueden indicar activo.
- Lo anterior (y lo registrado como «ya está en los libros») queda sin subcuenta: la historia no se reescribe. Una baja o reclasificación saca de la subcuenta lo que ella tiene y el resto de la cuenta sin subcuenta.
- El asiento de depreciación lleva el gasto agrupado y una línea por activo en la acumulada. Con más de unos 1.000 activos la comprobación del asiento se vuelve lenta (`shortcut` en la migración).

**Compra**

- El concepto `COMPRA-ACTIVO` (uso `activo_compra`) lo crea la migración en las organizaciones con categorías, y la función lo crea si falta. No lleva regla contable: la cuenta es la de la categoría. «Egresos» lo rechaza.
- Reglas de caja, periodo, cierre, saldo y banco: las de un egreso. **El dinero sale con la fecha de hoy** (egreso y asiento); la fecha de compra es solo la del activo (factura o recibo), puede ser anterior y nunca futura. En dólares, la tasa de hoy y el costo queda en Bs.
- Entre la fecha de compra y el día del pago, el activo ya sale en el reporte y ya se deprecia desde su mes, pero su costo no está en los libros: la comparación lo cuenta desde el pago. Ninguna reclasificación, deterioro o baja puede llevar una fecha anterior al pago; una mejora sí (instalación pagada antes), y cuenta en los libros desde la suya. Si la compra se anula, a una fecha anterior al pago el activo no sale en el reporte.
- Una compra con fecha de una gestión anterior a la de hoy se rechaza: se registra como deuda por pagar y el activo con «Ya está en los libros».
- Reintentar el mismo envío no compra dos veces. Además, si hoy ya hay una compra viva en la misma moneda y al mismo proveedor, pide confirmar antes de guardar (como en «Egresos»).
- El importe tiene el tope de los egresos (Bs o $us 999.999,99), por el monto en letras del comprobante. Una compra mayor se registra con la casilla y su pago aparte, o hay que subir el tope.
- Categoría, costo y lo ya depreciado de un activo comprado no se editan. La fecha de compra sí, mientras no tenga depreciación ni movimientos, y entre el inicio de la gestión del pago y el día del pago.
- Con una compra vigente, la categoría no cambia su cuenta del activo (la acumulada queda fija cuando hay depreciación).
- El asiento de una compra registrada no se puede anotar como la compra de otro activo. El concepto de la compra no lleva fondo ni sale en «Distribución por fondo».
- En «Ya está en los libros» se puede anotar, opcional, el número del asiento de la compra (lo comprado a crédito): así una mejora no lo cuenta otra vez.
- **Anular la compra** usa la anulación de egresos. Se rechaza si el activo tiene depreciación, mejora, reclasificación, deterioro o baja vigentes. Si pasa, el activo queda dado de baja («Compra anulada») con la fecha de la anulación, para que el reporte a fechas anteriores siga cuadrando; no se revive.
- **Compra enlazada por su número de asiento (1-ene-2027):** ese asiento tampoco se anula con depreciación, movimientos o baja vigentes, y con él anulado el activo no se deprecia, no se mueve ni se da de baja. Para reclasificar o dar de baja, la ficha tiene que decir ese número (o el de los saldos de apertura) ([`revision-contable-1-ene.md`](revision-contable-1-ene.md)).
- La web publicada sigue funcionando entre la migración y el despliegue: `guardar_activo` no cambia de firma y `activos_fijos()` solo agrega columnas.

**Vida útil y grupos**

- La lista de categorías sale en grupos según la cuenta del activo. En `1230301`, `1230302`, `1230804` y `1230806` el alta pregunta «¿Qué bien es?» y propone los años; lo demás se escribe a mano. No se cambió ningún fondo ni ninguna vida útil de categoría.

**Fuera de alcance:** la mejora se sigue pagando aparte y enlazando por el número de su asiento.

## Falta o no está verificado

- La mejora confía en quien la registra: el sistema comprueba que el asiento cargó la cuenta y que queda importe sin anotar, no que ese asiento sea de esa obra. Una compra que no se enlazó en su ficha se ve como disponible; la comparación con los libros mostraría la diferencia.
- El reporte y la comparación a una fecha pasada usan la categoría y la vida de entonces solo para lo que cambió por un movimiento; un cambio de vida hecho a mano en la ficha o en la categoría se ve con su valor actual.

- Baja a mitad de un mes que ya se depreció entero: se acepta, y el reporte a un día intermedio de ese mes muestra una diferencia. A fin de mes cuadra.
- No registrar a mano la depreciación de un activo que está en el registro: el sistema no la ve y la volvería a proponer.
- Vidas útiles iniciales del D.S. 24051 cargadas en 8 de las 11 categorías que se deprecian (migración `20270210350000`, [fuente](fuentes/vidas-utiles-activos-2026-12-28.md)). Obras complementarias y otros activos quedan sin vida: va en la ficha de cada activo. Faltan el fondo de cada categoría y los valores residuales, que define la contadora.
- «Dep. del año» del reporte suma lo registrado aquí, con una línea aparte para los dados de baja: el total es el gasto del Mayor por depreciación. No incluye lo depreciado antes del sistema ni lo anotado a mano.
- La comparación con los libros muestra «Sin cuenta elegida» cuando hay costo o depreciación en categorías sin cuenta.
- Las categorías del plan modelo se crean al aplicar la migración, en las organizaciones con un plan activado (el que rige hoy o, si todavía no rige ninguno, el próximo). Un plan cargado después trae las cuentas, pero no las categorías.
- Amortización de intangibles: es el mismo cálculo. Desde la migración `20270210350000` (CTO, 28-dic) están encendidas sus cuentas (`12501…`, `12502…`, `6210107`) y creadas dos categorías, software (`1250101`) y otros intangibles (`1250102`); falta su vida útil, que la tabla no trae, y su fondo.
- Las cuentas de la categoría conservan su código al cambiar de plan de cuentas ([`plan-cambio-plan.md`](plan-cambio-plan.md)).
- Impresora real, Excel de Windows y lector de pantalla.
