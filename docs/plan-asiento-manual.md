# Plan: asiento manual desde la pantalla (CTB-04)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | El CEO preguntó el 21-dic cómo se hacen los asientos diarios y no encontró dónde |
| Estado | Por construir. **Antes del 28-dic** (CTO, 21-dic), después del pase automático a banco |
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

El CEO confirmó el 21-dic que el día se cierra: precierre, arqueo, ajuste de la diferencia y cierre definitivo. Está en [`plan-cierre-a-banco.md`](plan-cierre-a-banco.md). No hay apertura: el día siguiente empieza solo.

**Cierre de mes:** la base ya lo tiene (`cambiar_estado_periodo`: abierto, en revisión, cerrado) y rechaza registros en un mes cerrado, pero tampoco hay pantalla. Entra en esta misma entrega: la contadora lo necesita para cerrar diciembre.
