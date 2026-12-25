# Plan: informe económico a las bases (CC-02)

| | |
|---|---|
| Fecha | 23-dic-2026 |
| Historia | CC-02 (SIS-102) |
| Rama | `feat/informe-bases`, migración `20270130100000_informe_bases.sql`, prueba `157_informe_bases` |
| Origen | Hoja de trabajo mensual de la contadora y pedido del CEO del 20-dic ([`fuentes/archivos-ceo-2026-12-20.md`](fuentes/archivos-ceo-2026-12-20.md)) |

## Objetivo

Decir a las bases, para cualquier periodo de hasta un año, con cuánto dinero se empezó, cuánto entró, en qué se gastó y cuánto queda, por rubro y por fondo. Dos versiones de las mismas cifras: **resumen** de una página y **detalle** por documento para los fiscalizadores.

## Decisiones

1. **Por lo cobrado y lo pagado**, no por lo devengado. Sale de los asientos que mueven una caja o un banco: cada línea que no es de caja explica una parte del dinero que entró o salió.
2. **Tres secciones:** ingresos, egresos y «no es ingreso ni gasto» (ahorros de socios, préstamos, compra de activos y materiales, dinero por rendir). Los traspasos entre cajas y bancos van aparte: no cambian el total.
3. **Cobrar una deuda ya reconocida** (hojas atrasadas, multas) cuenta como el ingreso que la originó, en su cuenta y en sus fondos, en proporción a lo cobrado. Igual al pagar una compra a crédito. Las deudas de la apertura no tienen ese origen: van en «no es ingreso ni gasto».
4. **Rendir dinero** no mueve la caja, pero ese día se sabe en qué se gastó: el gasto entra en egresos y la misma cifra vuelve en «no es ingreso ni gasto». También el entregado antes del sistema (apertura). Condonar un préstamo que salió de caja se ve igual; condonar una deuda que nunca fue dinero no aparece.
5. **El costo de los materiales vendidos** no sale: no es dinero. El dinero salió al comprarlos.
6. **Un recibo y su anulación en el mismo periodo** no aparecen. Si se anuló en otro periodo, la anulación resta en el suyo.
7. **La apertura** es saldo anterior aunque su fecha caiga dentro del periodo.
8. **Comprobación:** saldo anterior + ingresos − egresos + lo demás = saldo de cajas y bancos en el libro. Si no, el informe muestra la diferencia. También avisa de operaciones sin asiento.
9. **Quién:** contadora y administrador; delegado y fiscalizadores lo ven y lo descargan (ya ven los libros). Auxiliar y secretaria, no.
10. **PDF:** el botón Imprimir, como en los demás reportes. **Excel:** resumen y detalle en el mismo archivo.

11. **Rubro:** es el grupo de nivel 4 del plan («Frecuencias», «Multas y otros cobros»). El de los estados financieros junta hojas, frecuencias y trámites.

## Límites

- **Gasto devengado con asiento manual y pagado después** (sueldos, impuestos o intereses contra un pasivo): el pago sale en «no es ingreso ni gasto» y el informe lo avisa con el nombre de la cuenta. Para que salga como gasto se registra como cuenta por pagar en «Cuentas». Lo mismo pasaría con las hojas si se contabilizan como anticipo ([`plan-anticipos.md`](plan-anticipos.md)): resolverlo antes de elegir esa opción y al hacer las planillas.
- **Apertura corregida después del periodo:** el saldo de esa fecha incluye la equivocada, igual que el libro. Se avisa.
- **Reclasificar un gasto con un asiento manual** cambia los libros y no este informe: no mueve dinero.

## Verificación

- Un caso por regla, con las cifras a mano. Suma de fondos = ingresos y egresos del resumen. Detalle = resumen. Saldo final = Sumas y Saldos de las cuentas de caja.
- Los seis roles, y otra organización.
