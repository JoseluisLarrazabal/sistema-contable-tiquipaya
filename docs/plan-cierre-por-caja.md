# Plan: precierre y cierre de cada quien en sus cajas

| | |
|---|---|
| Fecha | 29-dic-2026 |
| Pedido | CTO, 29-dic: «le daremos acceso a cajas y arqueo, pero solo que vea sus propias cajas, debe poder hacer el arqueo para cerrar su caja la auxiliar» y «la auxiliar puede hacer cajas, arqueo, precierre y demás, pero de sus propias cajas según órdenes de la contadora». También la caja especial de ahorros |
| Cambia | El principio «el día es de todo el sindicato, no de una caja» de [`plan-cierre-a-banco.md`](plan-cierre-a-banco.md). Lo demás de ese plan sigue |
| Estado | Terminado y en producción el 29-dic: parte 1 en #200, parte 2 en #205 (migración `20270228000000`). Dos revisiones independientes; la segunda encontró que un faltante se podía ajustar dos veces (regla 15), corregido antes de publicar. Sin verificar: recorrido con las sesiones reales y dos ajustes simultáneos en la misma caja. El banco de destino de las cajas de la Contadora y la Auxiliar se puso el 1-ene-2027 (`20270311000000`) |

## Parte 1: ver y contar

La auxiliar entra a «Cajas y arqueo»: saldos y movimientos de las cajas que tiene asignadas. Migración `20270225100000`. No ve bancos ni cajas de otra persona. Ve todo lo que entra y sale de su caja, aunque lo registre Contabilidad.

## Parte 2: precierre y cierre propios

Hoy un precierre frena todas las operaciones de esa fecha en todo el sindicato. Si lo hiciera la auxiliar, dejaría a la contadora sin cobrar.

1. **Dos alcances.** General (Contabilidad y Administración): todas las cajas, como hoy. Parcial (auxiliar): solo las cajas asignadas a quien lo hace; la del delegado no entra, la cierra Contabilidad. Se marca con `precierre.parcial` y sus cajas son las de `precierre_saldo`.
2. **La barrera se mira por caja.** Una operación se rechaza si su caja de origen o de destino está en un precierre o cierre de esa fecha o posterior. Uno general frena todas; uno parcial, solo las suyas.
3. **Ninguno frena al otro** (CTO, 29-dic: «¿qué pasa si ella no va un día? debe poder trabajar independientemente la auxiliar»). La auxiliar hace su precierre aunque haya uno general abierto de la misma fecha o anterior: sus cajas pasan a su parcial y dejan de pertenecer al general. Contabilidad hace el general aunque haya un parcial abierto: deja fuera esas cajas y lo dice en pantalla. Una caja está en un solo precierre abierto; se decide bajo candado.
4. **El general no toca lo de un parcial.** No pide contar, no cuenta ni pasa al banco una caja con un parcial abierto, o cerrado de esa fecha o posterior (tampoco si su pase salió después de esa fecha). Si la auxiliar no trabajó o no cerró, sus cajas entran en el general como hoy. Un parcial abierto de un día anterior también las deja fuera: Contabilidad lo cierra o lo reabre.
5. **Cierre parcial:** exige el arqueo de sus cajas y pasa su efectivo al banco de destino de cada una, con las mismas reglas de importe, fecha y confirmación. Sin destino no hay pase.
6. **La auxiliar reabre su propio parcial** mientras no lo haya cerrado (se equivocó o llegó un socio), con motivo y en la bitácora. Las cajas que venían de un general abierto vuelven a él. Lo cerrado, los pases, las anulaciones y lo ajeno siguen siendo de Contabilidad y Administración. Los ajustes de arqueo no cambian: la auxiliar cierra con la diferencia justificada.
7. **Pantalla:** «Cierre del día» para la auxiliar solo con sus cajas. Contabilidad ve además los precierres parciales abiertos y puede cerrarlos o reabrirlos.
8. Los cierres anteriores son generales: la migración no cambia ninguno.
9. **El arqueo del día nuevo compara con el saldo de hoy.** Con un general anterior abierto, si una caja propia de la auxiliar se movió después de esa fecha, su conteo usa el saldo de hoy; el de la caja del delegado y el de Contabilidad siguen siendo los del día que se cierra. Ese control no anula el conteo que Contabilidad hizo para el general.
10. **Pase de un parcial atrasado:** si al cerrarlo Contabilidad ya cerró o precerró ese día, el pase lleva la fecha siguiente a la del general. Nunca escribe en ese día.
11. **Ajuste de arqueo en un parcial atrasado:** lleva la fecha del parcial, aunque el general de un día posterior ya esté cerrado (es la diferencia de ese día).
12. **Caja compartida:** el parcial toma solo las cajas propias que no estén ya cerradas para esa fecha (por un cierre de esa fecha o posterior, o por un pase fechado después). Si no queda ninguna, lo dice.
13. **Días sin cerrar, caja por caja:** desde el último cierre que de verdad incluyó cada caja (la que nunca entró en uno, desde el primer cierre general). Las que están en un parcial abierto no avisan: ya se ven en «parciales».
14. **Contabilidad ve los cierres de cada quien** desde el último cierre general: los de esa fecha en adelante y los que se cerraron después, sin tope.
15. **Un faltante no se ajusta dos veces:** si después de un conteo se registró otro ajuste de arqueo en esa caja (sin anular), de la fecha que sea, ese conteo ya no se ajusta: se cuenta de nuevo.

## Archivos críticos

`app.precierre_vigente`, `app.barrera_cierre`, `app.operacion_cierre`, `app.cierre_cajas`, `app.fechas_precierre`, `app.conteo_superado`, `app.conteo_pide_motivo`, `app.periodo_sin_adelantar`, `app.arqueo_anulaciones`, `app.arqueo_usuarios`, `app.aviso_pase`; `precierre_dia`, `cerrar_dia`, `reabrir_dia`, `cierre_estado`, `registrar_conteo`, `arqueo_datos`, `cajas_sin_arqueo`, `cambiar_fecha_pase`, los tres de ajuste y `resumen_dia`; `src/app/(app)/caja/cierre` y `src/lib/cierre.ts`.

## Verificación

- Las pruebas del cierre pasan sin cambiarles el resultado, salvo cinco aserciones que exigían que la auxiliar no entrara (122: cuatro; 238: una). El alcance general se comporta igual.
- Parcial abierto: la contadora cobra en su caja con esa fecha; la auxiliar no cobra en la suya; un traspaso entre las dos se rechaza.
- Parcial cerrado y después general del mismo día: un solo pase por caja y ningún conteo de más.
- La auxiliar no cierra, no reabre ni ve un precierre ajeno. Reabre el suyo sin cerrar y sigue cobrando.
- Contadora ausente con un general abierto, y varios días seguidos sin ella: la auxiliar cobra, cuenta y cierra; la contadora cierra después sin contar ni pasar dos veces. Auxiliar ausente: el general incluye sus cajas.
- Caja y libro mayor iguales en todos los casos. Concurrencia: cobro contra precierre parcial, parcial contra general a la vez y dos cierres parciales a la vez.
- Fin de mes y cambio de gestión con un parcial abierto: cuenta como día sin cerrar y el mes no pasa a revisión.

## Lo que todavía hace esperar a la auxiliar

- **Un general abierto con la fecha de hoy frena también sus cobros de hoy**, aunque ella ya haya hecho o reabierto su parcial (el general frena todas las cajas). Propuesta: que Contabilidad haga su precierre al final del día. Cambiarlo sería dejar entrar dinero en un día ya precerrado.
- **Un general cerrado con la fecha de hoy** frena a todos hasta mañana, como antes.
- **Fin de gestión:** para cerrar el último día del año tiene que estar abierta la gestión siguiente, porque el pase lleva fecha de enero.
