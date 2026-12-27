# Plan: «El día del sindicato» en Resumen

| | |
|---|---|
| Fecha | 26-dic-2026 |
| Origen | CEO, por medio del CTO: quiere en el sistema la página 19 del capítulo 3, «El ciclo contable» («Simulemos un día del sindicato») |
| Encargo del CTO | Decidir dónde va y si se puede mejorar |
| Estado | Construido en `feat/dia-sindicato` (26-dic). Sin publicar: falta la revisión, y la migración `20270207200000` en producción pide permiso aparte |

## Qué muestra la página

Una tabla con las operaciones del día (caja inicial, venta de hojas, ahorros recibidos, bono, papelería, depósito al banco) y seis cifras: caja final, aumento en bancos, ingresos, aumento del pasivo por ahorros, gastos y excedente. Sus cuentas cuadran: 1.000 + 900 + 100 − 200 − 50 − 500 = 1.250, y 900 − 250 = 650.

## Dónde va

Al comienzo de **«Resumen»**, con la fecha de hoy y un selector de día. Hoy Resumen tiene saldos actuales y cifras del año, pero nada de un día. No va en Reportes: esos son listados por recibo o por caja. Lo ven Administración y Contabilidad, como el resto de Resumen.

Se entiende que se pide con datos reales. Para simular ya está el sistema de práctica, que tendrá la misma pantalla.

## Mejoras

1. **Con signo y en orden.** Caja inicial, lo que entró, lo que salió y caja final: la tabla llega sola a la cifra. En la página todo va sin signo y el depósito parece un gasto más.
2. **Tres grupos:** ingresos y gastos; ahorro, que es dinero de los socios; y dinero que solo cambia de lugar (depósitos y traspasos).
3. **Cada renglón abre su detalle:** los recibos o el asiento.
4. **Excedente del día y del mes.** El del día solo engaña: el día que se pagan sueldos sale déficit.
5. **Caja general y caja de ahorros por separado.** Dólares aparte, sin sumarlos con bolivianos.
6. **Aviso de lo que falta** en lugar del recuadro de supuestos: día sin cerrar, operaciones sin asiento, o caja que no coincide con los libros.
7. Se imprime en una hoja carta.

## Cómo se hace

- Una función nueva de lectura, `public.resumen_dia(fecha)`, para ADM y CON. Caja, bancos y ahorro salen de sus operaciones; ingresos, costos y gastos, de los asientos. Las reglas de cálculo son las que ya usan Caja y Estados financieros.
- Los renglones salen de los conceptos y cuentas que tuvieron movimiento, no de una lista fija.
- Costos y gastos van juntos en la cifra «Gastos», con su separación en el detalle. Un gasto sin salida de caja (material usado, depreciación) cuenta en gastos y no en la tabla de caja; se dice en una línea.

## Cómo se comprueba

1. El ejemplo de la página 19, cargado en la base de pruebas, da las seis cifras exactas.
2. Caja inicial más entradas menos salidas es igual a la caja final y a la del arqueo, también con anulaciones y dólares.
3. Las sumas del mes son iguales a las de Estados financieros de ese periodo.
4. Un día sin movimiento muestra la caja y ceros, no un error.
5. AUX, SEC, VEN y FIS no pueden llamar a la función.

## Cómo quedó

Migración `20270207200000_resumen_dia`, prueba 203, pantalla `src/app/(app)/resumen/dia.tsx`.

- **Orden en pantalla:** selector de día, seis cifras, «Por atender», tabla. La tabla crece con el día; puesta antes, «Por atender» quedaba a más de 1.500 píxeles. En el papel salen las cifras y la tabla, sin «Por atender».
- **«Cobros y pagos»** en lugar de «Ingresos y gastos»: en la tabla también entran cobros de deudas, préstamos y garantías, que no son ingreso.
- **Cifras de los libros** (ingresos, costos, gastos, excedente): una sola suma de asientos del primer día del mes a la fecha, sin cierre ni traspaso de plan; costos = gasto de código 5. La prueba 203 exige igualdad con `estados_financieros`, día y mes, también 1-ene, 31-dic y después del asiento de cierre.
- **Cobro y pago del mismo concepto** (venta y compra): van en renglones aparte, «(cobro)» y «(pago)». «Dinero que cambia de lugar» sigue neto.
- **«Pasivo por ahorros»**, como la lámina del CEO, con la nota «Aumento del día en lo que se debe devolver a los socios».
- **Día sin cerrar:** avisa solo si ese día tuvo algo que se cierra, como en `cierre_estado`: ni solo el pase automático al banco, ni solo movimientos del banco, ni solo asientos manuales.
- **Aviso de descuadre:** abre Conciliación al corte de ese día.
- **Qué abre cada renglón:**
  - una sola operación: su recibo;
  - varias de una misma caja: la caja de ese día;
  - un concepto repartido en varias cajas: el Diario de ese día, filtrado por Ingreso o Egreso y buscando el nombre del concepto. Es una búsqueda por texto: también trae asientos cuya glosa o cuenta tenga esas palabras (p. ej. «Hoja de ruta» trae «reposición de hoja de ruta»), cada asiento entero;
  - otro renglón en varias cajas (depósito, ahorro, anulaciones, retenciones): el Diario de ese día completo.
- **Anulado el mismo día:** no sale en la tabla (suma cero); se dice cuántos fueron. Lo anulado de días anteriores va en «Anulaciones».
- **Saldos de apertura:** salen como renglón propio y no cuentan como aumento del ahorro ni de los bancos.
- **Sin caja:** si hay ingresos o gastos que no pasaron por la caja ese día (banco, crédito, material usado, depreciación), una línea lo dice.
- **Visto en el navegador** (datos ficticios, alterando la base local a mano para forzar los avisos): saldos de apertura, arqueo, día sin cerrar, operación sin asiento, «Día cerrado», descuadre, cobro y pago del mismo concepto.
- **Tiempo de `resumen_dia`** (base local, 1 CPU, 40.000 operaciones y 80.000 líneas por año): 1 año, de 0,57–0,86 s a 0,16 s; 5 años, de 3,0–3,2 s a 0,80–0,83 s. Sigue creciendo con la historia por los saldos de caja y la comprobación contra los libros.
