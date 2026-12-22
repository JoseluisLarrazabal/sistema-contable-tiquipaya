# Plan: asiento manual desde la pantalla (CTB-04)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | El CEO preguntó el 21-dic cómo se hacen los asientos diarios y no encontró dónde |
| Estado | Por construir. Estaba en enero (F2-B); **se propone adelantarlo**, después del pase automático a banco |
| Rama | `feat/asiento-manual` |

## Qué falta

El libro diario se consulta en Contabilidad y se llena solo con cada cobro, pago, ahorro y traspaso. No hay pantalla para escribir un asiento a mano. La base ya sabe validarlo y numerarlo (`app.crear_asiento`), pero la función es interna. Hace falta para depreciación, provisiones, ajustes, reclasificaciones y anticipos que pasan a ingreso (casos de `asientos_guia.csv`).

## Diseño

1. Solo CON registra. ADM consulta y anula.
2. Fecha, glosa, respaldo y dos o más líneas: cuenta, debe o haber, fondo si es ingreso o gasto, persona si la cuenta la exige. No se guarda si no cuadra.
3. No se aceptan cuentas de caja ni de banco (el dinero se mueve con recibo o traspaso, para que caja y mayor coincidan), ni cuentas de deudas (se mueven desde `/cuentas`).
4. Solo en un mes abierto y sin fecha futura.
5. No se edita ni se borra: se anula con un asiento inverso y motivo.
6. Clave de reintento, como las demás pantallas de dinero.

## Apertura y cierre del diario

El diario no se abre ni se cierra cada día: cada operación queda en su fecha y no se puede modificar. Lo que se cierra cada día es la **caja**, con el arqueo. Si la contadora necesita cerrar el diario por día, se diseña aparte.

**Cierre de mes:** la base ya lo tiene (`cambiar_estado_periodo`: abierto, en revisión, cerrado) y rechaza registros en un mes cerrado, pero tampoco hay pantalla. Entra en esta misma entrega: la contadora lo necesita para cerrar diciembre.
