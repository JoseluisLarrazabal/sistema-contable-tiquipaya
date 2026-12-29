# Plan: precierre y cierre de cada quien en sus cajas

| | |
|---|---|
| Fecha | 29-dic-2026 |
| Pedido | CTO, 29-dic: «le daremos acceso a cajas y arqueo, pero solo que vea sus propias cajas, debe poder hacer el arqueo para cerrar su caja la auxiliar» y «la auxiliar puede hacer cajas, arqueo, precierre y demás, pero de sus propias cajas según órdenes de la contadora». También la caja especial de ahorros |
| Cambia | El principio «el día es de todo el sindicato, no de una caja» de [`plan-cierre-a-banco.md`](plan-cierre-a-banco.md). Lo demás de ese plan sigue |
| Estado | Parte 1 en #200. Parte 2 por construir |

## Parte 1: ver y contar

La auxiliar entra a «Cajas y arqueo»: saldos y movimientos de las cajas que tiene asignadas. Migración `20270225100000`. No ve bancos ni cajas de otra persona. Ve todo lo que entra y sale de su caja, aunque lo registre Contabilidad.

## Parte 2: precierre y cierre propios

Hoy un precierre frena todas las operaciones de esa fecha en todo el sindicato. Si lo hiciera la auxiliar, dejaría a la contadora sin cobrar.

1. **Dos alcances.** General (Contabilidad y Administración): todas las cajas, como hoy. Parcial (auxiliar): solo las cajas asignadas a quien lo hace; la del delegado no entra, la cierra Contabilidad. Se marca con `precierre.parcial` y sus cajas son las de `precierre_saldo`.
2. **La barrera se mira por caja.** Una operación se rechaza si su caja de origen o de destino está en un precierre o cierre de esa fecha o posterior. Uno general frena todas; uno parcial, solo las suyas.
3. **Una caja está en un solo precierre a la vez.** Con uno parcial abierto, el general se rechaza y dice de quién es; Contabilidad lo cierra o lo reabre. Con el general abierto, el parcial se rechaza.
4. **Lo cerrado no se vuelve a cerrar.** El cierre general de un día no pide contar ni pasa otra vez al banco las cajas que ya cerró un parcial de ese día o posterior.
5. **Cierre parcial:** exige el arqueo de sus cajas y pasa su efectivo al banco de destino de cada una, con las mismas reglas de importe, fecha y confirmación. Sin destino no hay pase.
6. **Reabrir y anular siguen siendo de Contabilidad.** Evita que quien contó cambie sola lo contado (motivo original del cierre: control contra el retiro de dinero). Los ajustes de arqueo tampoco cambian: la auxiliar cierra con la diferencia justificada.
7. **Pantalla:** «Cierre del día» para la auxiliar solo con sus cajas. Contabilidad ve además los precierres parciales abiertos y puede cerrarlos o reabrirlos.
8. Los cierres anteriores son generales: la migración no cambia ninguno.

## Archivos críticos

`app.precierre_vigente`, `app.barrera_cierre`, `app.operacion_cierre`, `app.cierre_cajas`, `app.fechas_precierre`, `app.conteo_superado`, `app.conteo_pide_motivo`, `app.periodo_sin_adelantar`, `app.arqueo_anulaciones`, `app.arqueo_usuarios`, `app.aviso_pase`; `precierre_dia`, `cerrar_dia`, `reabrir_dia`, `cierre_estado`, `registrar_conteo`, `arqueo_datos`, `cajas_sin_arqueo`, `cambiar_fecha_pase`, los tres de ajuste y `resumen_dia`; `src/app/(app)/caja/cierre` y `src/lib/cierre.ts`.

## Verificación

- Las pruebas 122 y las demás del cierre pasan sin cambiarles el resultado: el alcance general se comporta igual.
- Parcial abierto: la contadora cobra en su caja con esa fecha; la auxiliar no cobra en la suya; un traspaso entre las dos se rechaza.
- Parcial cerrado y después general del mismo día: un solo pase por caja y ningún conteo de más.
- La auxiliar no cierra, no reabre ni ve un precierre ajeno.
- Caja y libro mayor iguales en todos los casos. Concurrencia: cobro contra precierre parcial, y parcial contra general.
- Fin de mes y cambio de gestión con un parcial abierto.
