# Plan: devolución de ahorros (AHO-03, SIS-68)

Estado: construida el 23-dic-2026. Migración `20270126100000_devolucion_ahorros`, sin aplicar en producción (necesita permiso nuevo del CTO).

## Objetivo

Devolver a cada socio lo que ahorró, con recibo, sin que nadie reciba más de lo que tiene y sin que figure como gasto.

## Reglas

Fuentes: [`respuestas-contadora-2026-12-17-entrega01.md`](fuentes/respuestas-contadora-2026-12-17-entrega01.md) (06–08), [`respuestas-ceo-2026-12-10.md`](fuentes/respuestas-ceo-2026-12-10.md) (4) y [`plan-roles.md`](plan-roles.md).

| | Ordinaria | Anticipada |
|---|---|---|
| Cuándo | Dentro de la campaña que fija el comunicado de la dirigencia | Cualquier día |
| Quién | Secretaria de ahorro, contadora, superadministrador | Solo la contadora |
| Motivo | — | Venta de la línea o emergencia de salud, con carta |
| Importe | Completo; una parte solo la contadora o el superadministrador | Completo o una parte |

- Sin interés y sin descontar deudas. La auxiliar no devuelve. Delegado y fiscalizadores ven.
- Asiento: Debe `2140101` (por socio), Haber caja de ahorro. No es gasto.
- Sale de la caja de ahorro asignada a quien devuelve. Si no alcanza, primero se trae del banco de ahorros con un traspaso.
- El sistema arranca sin saldos: solo se devuelve lo registrado desde la puesta en marcha, y la pantalla lo dice. La devolución de 2026 se hace en el sistema actual o a mano.

## Cómo quedó

1. `app.campana_ahorro`: desde, hasta (60 días como mucho) y comunicado. La guardan CON y ADM. Mientras una campaña no terminó, guardar mueve sus fechas, aunque pasen a otro año; cada cambio queda en la bitácora.
2. `registrar_devolucion_ahorro(clave, datos)`: usa el concepto de ahorro en sentido de salida, con la serie AH. Repetir la clave devuelve la misma operación.
3. El disparador `operacion_ahorro_saldo` impide que el saldo de un socio en un vehículo (y su total) quede negativo, venga de donde venga la salida. El saldo es por vehículo y persona desde `20270224000000`. También rechaza anular un ahorro que ya se devolvió: primero se anula la devolución.
4. `guardar_regla_simple` crea a la vez la regla de entrada y la de salida del ahorro. En dólares lo hace la pantalla «Traspasos y ahorro en dólares».
5. Pantalla `/ahorros/devolucion`: campaña, lista de saldos por socio y vehículo, formulario, devoluciones hechas, reimprimir y anular.
6. Recibo: el diseño del comprobante de egreso con el título «Devolución de ahorro», el número AH, el comunicado o la carta y dos firmas.

## Decisiones

- **De a un socio, no en lote.** El backlog dice «proceso masivo con control». El dinero se entrega en mano y cada socio firma, así que el control es la lista de pendientes con su total. Un lote registraría como entregado dinero que sigue en la caja.
- **La serie es la misma del ahorro (AH).** Los movimientos del socio se leen seguidos, y no hace falta configurar otra.
- **Un candado de ahorro por sindicato**, después de la caja y de la serie, justo antes del asiento. Con uno por socio, anular una carga de saldos (varios socios) se interbloqueaba con una devolución. No cuesta velocidad: la serie de asientos ya pone en fila todo.
- **La cuenta del ahorro no se cambia mientras haya ahorro por devolver:** lo ahorrado quedaría en una cuenta y la devolución bajaría otra. Un cambio de plan de cuentas sí la puede cambiar.
- **La devolución no sale si la cuenta que baja no tiene ese ahorro**, o si no se puede contabilizar. Cubre los demás caminos por los que puede cambiar la cuenta: otra fecha, otra moneda u otro concepto con el uso «ahorro».
- **No se deja un resto menor de 0,10:** ese es el importe mínimo de un recibo.

## Trampas

- Si una regla de ahorro se guardó antes de esta migración, le falta la de salida y la devolución se rechaza con el motivo. Se arregla volviendo a guardar la cuenta del ahorro. En producción no hay ninguna.
- Sin formato impreso en dólares, igual que el ahorro.
- La campaña lleva el año de su primer día.
- Repetir una clave con otro tipo, motivo o carta devuelve la primera devolución. La pantalla renueva la clave al editar.

## Verificación

- pgTAP `154_devolucion_ahorros` y la matriz de roles (`124`).
- `concurrencia_cajas.sh`, casos q, r y s: dos devoluciones simultáneas del mismo ahorro desde dos cajas, anular un ahorro mientras se devuelve y anular una carga de saldos mientras se devuelve a uno de sus socios.
- Navegador, con datos ficticios: secretaria, contadora, auxiliar, fiscalizador y móvil a 390 px.
- **Sin verificar:** impresión en papel, lector de pantalla y una campaña con cientos de socios.
