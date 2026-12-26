# Reglas del CEO para activos fijos: contraste y plan

| | |
|---|---|
| Fecha | 26-dic-2026 |
| Origen | [`fuentes/reglas-activos-ceo-2026-12-26.md`](fuentes/reglas-activos-ceo-2026-12-26.md), v1.0, «propuesta para validación de la contadora» |
| Contra | [`plan-activos.md`](plan-activos.md) (ACT-01 a ACT-03) y el plan `V1-1` en producción |
| Estado | **Aprobado por el CTO para construir (26-dic-2026).** Aplicarlo en producción pide permiso aparte |

En producción no hay categorías, ni activos, ni asientos: todo se puede corregir sin tocar historia.

## Ya cumple

- Tres cuentas por categoría: activo, acumulada y gasto. La ficha las toma de su categoría y no crea cuentas.
- Dos categorías pueden usar el mismo gasto con acumuladas distintas.
- El asiento junta el gasto por cuenta y fondo, y separa la acumulada por cuenta. No toca caja ni bancos.
- No repite un mes, no pasa del costo y el cierre anual registra solo lo que falta.
- La venta y la baja sacan costo y acumulada, y calculan ganancia o pérdida.
- El reporte compara el registro con el Mayor por cuenta. Cada cambio queda en la bitácora.
- Lo depreciado antes del sistema se escribe en la ficha y no pasa por el gasto.

## Falta o es distinto

| # | Regla del CEO | Hoy | Qué se hace |
|---|---|---|---|
| 1 | Acumulada propia para obras complementarias del Edificio Múltiple (`1240111`) | No existe; `1240104` sirve a las dos | Agregarla y dejar `1240104` para el Lavadero |
| 2 | Gasto propio de vehículos (`6210108`) y de otros activos (`6210109`) | Van juntos en `6210106` | Agregarlas y renombrar `6210106` |
| 3 | Trío de cuentas completo | `1230203`, `1230804` a `1230806` y sus acumuladas están apagadas, igual que `4310102` y `6410106` (venta y baja) | Encender las de la tabla del CEO, `1230303` y las dos de venta y baja; están sin movimiento |
| 4 | Una acumulada por cada cuenta de activo | Es una recomendación en pantalla; la base deja repetirla | Exigirlo en la base |
| 5 | Terrenos y obras en curso no se deprecian | Solo se bloquea la categoría con código `TERRENO` | Bloquear por cuenta: `12301…` y `1230303` |
| 6 | Se deprecia desde que está disponible para el uso | Se cuenta desde la fecha de compra | Fecha de disponibilidad en la ficha |
| 7 | Valor residual | No se admite | Campo en la ficha; el tope pasa a ser costo menos residual |
| 8 | Vida útil, tasa y método en la ficha de cada bien | La vida es de la categoría, igual para todos | La ficha propone la de la categoría y se puede cambiar; la tasa se muestra calculada; método, línea recta |
| 9 | Mejoras y reclasificaciones | Con depreciación registrada, costo y categoría quedan fijos | Dos acciones con asiento e historial: sumar una mejora y pasar de obra en curso a edificación |
| 10 | Deterioro dentro del valor neto | Solo por asiento manual; la ficha no lo ve | Registrarlo por bien, con `6410105` y `1240201` |
| 11 | No calcular hasta verificar las tres cuentas | Se avisa al registrar | Estado «Falta completar» en la categoría |
| 12 | Crear una cuenta de activo con su acumulada y su gasto | Tres altas sueltas | Asistente, dentro de la parte 3 de [`plan-modulo-plan-cuentas.md`](plan-modulo-plan-cuentas.md) |

## Lo que el documento no dice

Son deducciones del equipo técnico al comparar el documento con el sistema; no las dijo el CEO ni la contadora.

1. **El saldo es viejo.** Bs 3.274,48 es al 15/01/2026 (lo dice el documento, que también pide conciliarlo antes de la apertura) y el sistema parte a fines de diciembre. Si en los libros actuales no se registró más, falta la depreciación de 2026. Además el sistema trabaja por meses completos y esa fecha cae a mitad de mes.
2. **Es muy poco** frente a los cerca de Bs 13,9 millones en terrenos y edificios ([`evaluacion-contable.md`](evaluacion-contable.md), sección 1); no está separado cuánto es terreno, que no se deprecia. O los edificios nunca se depreciaron, o es de otros bienes. Si no se depreciaron, la contadora decide cómo se corrige; no es gasto de 2027.
3. **Quién paga el gasto.** Cada gasto lleva fondo y el documento no lo nombra. Hace falta uno por categoría.
4. **Intangibles:** conserva `6210107` pero no da su trío. En el plan ya están `1250101` con `1250201` y `1250102` con `1250202`. Sirve el mismo cálculo.
5. **Mejora o reparación:** hace falta un criterio para decidir cuándo una obra suma al costo y cuándo es gasto.

## Orden

1. Cuentas (1 y 2) y candados (4, 5 y 11). Las 11 categorías quedan creadas con sus cuentas, sin vida útil ni fondo: no calculan hasta completarlas.
2. Ficha: disponibilidad, residual y vida propia (6, 7 y 8).
3. Mejoras, reclasificación y deterioro (9 y 10).
4. Asistente (12), con la parte 3 del módulo «Plan de cuentas».

La 1 conviene antes de cargar el primer activo. Las demás no bloquean el 28: la primera depreciación se registra a fin de mes.

## Lo define la contadora

Vida útil y residual de cada categoría, fondo de cada una, si se registra cada mes o una vez al año, a qué bienes corresponden los Bs 3.274,48 y la lista de bienes con fecha, costo y lo depreciado al 31/12/2026.

## Cómo se comprueba

Los 9 criterios del documento, uno por prueba, más: un activo con residual no baja de él; una obra en curso empieza a depreciarse el mes en que se reclasifica; una mejora cambia la cuota solo hacia adelante; el valor neto con deterioro cuadra con el Mayor.
