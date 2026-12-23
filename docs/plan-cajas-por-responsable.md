# Plan: una caja por responsable, y el ahorro al banco a mano

| | |
|---|---|
| Fecha | 22-dic-2026 |
| Origen | CEO, 22-dic, puntos 2 y 7, y el lineamiento de caja en dólares ([`fuentes/aclaraciones-ceo-2026-12-22.md`](fuentes/aclaraciones-ceo-2026-12-22.md)) |
| Historias | ARQ-07 (SIS-161), CTB-08 (SIS-162) |
| Rama | Por abrir, después de integrar inventario: los dos tocan los cobros |

## Qué cambia

Hoy hay una caja de efectivo por tipo y moneda, compartida (`caja_tipo_moneda_efectivo`). El sindicato trabaja con seis: principal y de ahorro de la contadora, principal y de ahorro de la auxiliar, la del delegado y la de la secretaria de ahorro (CEO y contadora, 22-dic). La cantidad se configura.

1. **Varias cajas por tipo y moneda.** Cada una con su cuenta contable. El plan modelo necesita cuatro cuentas más: caja M/N y caja de ahorros de la auxiliar, caja M/N del delegado y caja de ahorros de la secretaria.
2. **Cada usuario tiene su caja** por tipo y moneda, asignada en Configuración. Una caja puede tener varios usuarios. Quien no tiene caja asignada no puede cobrar, y el mensaje lo dice.
3. **Los cobros usan la caja de quien cobra**, sin elegirla. La función que la busca es una sola y la comparten todos los cobros.
4. **Arqueo, precierre y cierre, por caja.** El día se cierra cuando todas las cajas principales con movimiento están arqueadas. La caja del delegado la cuenta la contadora o la auxiliar y él firma como quien entrega (criterio técnico; falta confirmar quién firma como supervisor).
5. **Entrega de efectivo** de la auxiliar a la contadora: un traspaso entre cajas, con constancia para firmar.
6. **Pase automático solo de las cajas principales**, al banco general. En una caja de ahorro no se puede configurar.
7. **Ahorro al banco, a mano:** traspaso entre una caja de ahorro y la cuenta bancaria de ahorros, en los dos sentidos. Con otra cuenta o caja, rechazado. La vuelta hace falta para las devoluciones (AHO-03).
8. **Dólares en custodia:** otra caja en dólares, con el nombre y la cuenta que elija la contadora. Moverlos es un traspaso entre cajas propias, sin ingreso ni gasto, y nunca pasan solos al banco. El ajuste de cambio de fin de año es de FX-02.
9. La cuenta de una caja sigue siendo única, para que su saldo sea el del mayor.

## Trampas

- Unas 40 consultas buscan «la caja de ingresos en Bs» por tipo y moneda. Hay que revisarlas todas, no solo las de cobro: arqueo, reportes, configuración, egresos, deudas, inventario y apertura.
- Los reportes por tipo suman las cajas de un mismo tipo y moneda, y permiten ver una sola.
- En producción no hay cajas cargadas: no hay datos que migrar.
