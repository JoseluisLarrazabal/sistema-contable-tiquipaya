# Activos fijos: depreciación, venta y baja (ACT-02, ACT-03)

**Estado:** construido el 24-dic-2026. Migración `20270206300000_activos_depreciacion`, prueba 185, `supabase/tests/concurrencia_activos.sh`. Va sobre el registro de ACT-01 (migración `20270124200000`, prueba 132).

## Cómo se usa

1. **Una vez, en «Configuración», «Categorías y vida útil de los activos»:** cada categoría lleva su vida útil, la cuenta del activo, la del gasto, la de la depreciación acumulada y el fondo que paga el gasto. Una categoría por cuenta: si dos edificios van a cuentas distintas, son dos categorías. Las del plan modelo ya vienen creadas con sus cuentas (11 que se deprecian, 3 terrenos y obras en curso), sin vida útil ni fondo: mientras falten dicen «Falta completar» y su depreciación no se registra. Abajo se eligen las cuentas de ganancia y pérdida por la venta o la baja.
2. **Activos comprados antes de usar el sistema:** en la ficha se escribe lo ya depreciado y hasta qué mes. El cálculo sigue desde el siguiente. El costo y lo depreciado también tienen que estar en los saldos de apertura.
3. **Depreciación:** «Contabilidad», «Activos fijos», «Depreciación». Se elige el fin de mes, el sistema muestra el cálculo activo por activo y Contabilidad lo registra. Se puede registrar mes a mes o el año entero de una vez: el total es el mismo.
4. **Venta:** se cobra en «Otros ingresos» con un concepto que vaya a la cuenta de ganancia. Después, en la ficha del activo, «Venta o baja», se elige ese recibo. **Baja sin venta:** lo mismo, sin recibo.
5. **Reporte:** costo, depreciación acumulada y valor neto a la fecha que se pida, con la comparación contra los libros por cuenta. Se imprime o baja en Excel.

## Reglas

- **Terrenos (`12301…`) y obras en curso (`1230303`) no se deprecian.** Lo decide la cuenta del activo, no el nombre de la categoría.
- **Cada categoría lleva su cuenta del activo y su propia depreciación acumulada.** La cuenta del gasto sí se repite.
- **Sin vida útil no se calcula** ni se puede dar de baja un activo con meses pendientes.
- **Línea recta sobre el costo**, sin valor residual, por meses. El mes de la compra cuenta entero. Bs 8.000 a 4 años son 2.000 al año; Bs 6.000 a 5 años son 100 al mes.
- **Nunca dos veces el mismo mes ni más que el costo.** El saldo por depreciar se reparte entre los meses que quedan; el último se lleva los centavos.
- **Cambiar la vida útil** vale hacia adelante. Lo ya registrado no se toca.
- **Asiento de la depreciación:** Debe gasto (con su fondo), Haber depreciación acumulada, con fecha del último día del mes. El del 31-dic queda marcado como ajuste de cierre.
- **Asiento de la venta o la baja:** Debe depreciación acumulada, Haber costo. Lo que el activo todavía valía se descuenta de lo cobrado, y lo que no alcanza es pérdida. Ejemplo: vale 5.833,33 y se cobran 7.000, la ganancia es 1.166,67.
- **La venta y su recibo son del mismo año.** Si no, la ganancia quedaría repartida en dos.
- **Lo de un año se registra en ese año:** mientras diciembre siga abierto, no se registra el año siguiente con meses pendientes del anterior.
- **En el flujo de efectivo**, lo cobrado por la venta es inversión.
- **Antes de dar de baja** se registra la depreciación hasta el mes anterior.
- **Con depreciación registrada** no se cambian la categoría, la compra, el costo ni lo ya depreciado. Para corregirlos se anula antes la depreciación.
- **Anular** hace el asiento contrario con la misma fecha, si el mes sigue abierto. Primero la depreciación más reciente. El recibo de una venta no se anula mientras la baja esté vigente.
- **Un activo que nunca estuvo en los libros** se puede dar de baja sin asiento.
- Registran Contabilidad y Administración; el delegado y los fiscalizadores consultan.

## Decisiones del equipo técnico (24-dic)

- Vida útil, método y fondo los confirma la contadora: el sistema no trae valores puestos. En el plan modelo `4310102` y `6410106` (ganancia y pérdida) y las cuentas de activos quedan encendidas desde la migración `20270207300000`; falta elegir las dos de venta y baja en Configuración.
- El dinero de la venta entra por un recibo normal para que la caja y el arqueo no cambien.

## Falta o no está verificado

- Baja a mitad de un mes que ya se depreció entero: se acepta, y el reporte a un día intermedio de ese mes muestra una diferencia. A fin de mes cuadra.
- No registrar a mano la depreciación de un activo que está en el registro: el sistema no la ve y la volvería a proponer.
- Que la contadora confirme la vida útil de cada categoría y si alguna lleva valor residual (hoy no se admite).
- Amortización de intangibles: es el mismo cálculo; basta una categoría con sus cuentas.
- Las cuentas de la categoría conservan su código al cambiar de plan de cuentas ([`plan-cambio-plan.md`](plan-cambio-plan.md)).
- Impresora real, Excel de Windows y lector de pantalla.
