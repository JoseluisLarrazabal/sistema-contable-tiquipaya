# Reglas del CEO para activos fijos: contraste y plan

| | |
|---|---|
| Fecha | 26-dic-2026 |
| Origen | [`fuentes/reglas-activos-ceo-2026-12-26.md`](fuentes/reglas-activos-ceo-2026-12-26.md), v1.0, «propuesta para validación de la contadora» |
| Contra | [`plan-activos.md`](plan-activos.md) (ACT-01 a ACT-03) y el plan `V1-1` en producción |
| Estado | **Aprobado por el CTO para construir (26-dic-2026).** Aplicar en producción las etapas 1 y 2: autorizado el 26-dic («autorizado»). Etapas 1 y 2 construidas (migraciones `20270207300000` y `20270207400000`, pruebas 204 y 205). Etapa 3 construida el 27-dic (migración `20270209600000`, prueba 221), sin aplicar en producción |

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
| 1 | Acumulada propia para obras complementarias del Edificio Múltiple (`1240111`) | No existe; `1240104` sirve a las dos | Agregarla y dejar `1240104` para el Lavadero. **Hecho (etapa 1)** |
| 2 | Gasto propio de vehículos (`6210108`) y de otros activos (`6210109`) | Van juntos en `6210106` | Agregarlas y renombrar `6210106`. **Hecho (etapa 1)** |
| 3 | Trío de cuentas completo | `1230203`, `1230804` a `1230806` y sus acumuladas están apagadas, igual que `4310102` y `6410106` (venta y baja) | Encender las de la tabla del CEO, `1230303` y las dos de venta y baja; están sin movimiento. **Hecho (etapa 1)** |
| 4 | Una acumulada por cada cuenta de activo | Es una recomendación en pantalla; la base deja repetirla | Exigirlo en la base. **Hecho (etapa 1)** |
| 5 | Terrenos y obras en curso no se deprecian | Solo se bloquea la categoría con código `TERRENO` | Bloquear por cuenta: `12301…` y `1230303`. **Hecho (etapa 1)** |
| 6 | Se deprecia desde que está disponible para el uso | Se cuenta desde la fecha de compra | Fecha de disponibilidad en la ficha. **Hecho (etapa 2)** |
| 7 | Valor residual | No se admite | Campo en la ficha; el tope pasa a ser costo menos residual. **Hecho (etapa 2)** |
| 8 | Vida útil, tasa y método en la ficha de cada bien | La vida es de la categoría, igual para todos | La ficha propone la de la categoría y se puede cambiar; la tasa se muestra calculada; método, línea recta. **Hecho (etapa 2)** |
| 9 | Mejoras y reclasificaciones | Con depreciación registrada, costo y categoría quedan fijos | Dos acciones con asiento e historial: sumar una mejora y pasar de obra en curso a edificación. **Hecho (etapa 3)**: la mejora se enlaza al asiento que la pagó |
| 10 | Deterioro dentro del valor neto | Solo por asiento manual; la ficha no lo ve | Registrarlo por bien, con `6410105` y `1240201`. **Hecho (etapa 3)**: las dos se eligen en Configuración |
| 11 | No calcular hasta verificar las tres cuentas | Se avisa al registrar | Estado «Falta completar» en la categoría. **Hecho (etapa 1)** |
| 12 | Crear una cuenta de activo con su acumulada y su gasto | Tres altas sueltas | Asistente, dentro de la parte 3 de [`plan-modulo-plan-cuentas.md`](plan-modulo-plan-cuentas.md) |

## Se empieza en limpio

El CTO lo reafirmó el 26-dic: no se carga nada de 2026; el sistema empieza limpio con 2027. Quedan fuera los Bs 3.274,48 del documento, la depreciación de 2026 y la lista de bienes anteriores. El registro de activos arranca vacío y se llena con lo que se compre. Mientras los terrenos y edificios no estén cargados, el Balance no los muestra. Si algún día se cargan, la ficha ya admite lo depreciado antes del sistema.

## Lo que falta definir

1. **Quién paga el gasto.** Cada gasto lleva fondo y el documento no lo nombra. Hace falta uno por categoría.
2. **Intangibles:** el documento conserva `6210107` pero no da su trío. En el plan ya están `1250101` con `1250201` y `1250102` con `1250202`. Sirve el mismo cálculo.
3. **Mejora o reparación:** hace falta un criterio para decidir cuándo una obra suma al costo y cuándo es gasto.

## Orden

1. Cuentas (1 y 2) y candados (4, 5 y 11). Las 11 categorías quedan creadas con sus cuentas, sin vida útil ni fondo: no calculan hasta completarlas.
2. Ficha: disponibilidad, residual y vida propia (6, 7 y 8).
3. Mejoras, reclasificación y deterioro (9 y 10).
4. Asistente (12), con la parte 3 del módulo «Plan de cuentas».

La 1 conviene antes de cargar el primer activo. Las demás no bloquean el 28: la primera depreciación se registra a fin de mes.

## Lo define la contadora

Valor residual y fondo de cada categoría (las vidas útiles iniciales son las del [D.S. 24051](fuentes/vidas-utiles-activos-2026-12-28.md)), y si se registra cada mes o una vez al año. Hace falta recién con el primer activo comprado.

## Cómo se comprueba

Los 9 criterios del documento, uno por prueba, más: un activo con residual no baja de él; una obra en curso empieza a depreciarse el mes en que se reclasifica; una mejora cambia la cuota solo hacia adelante; el valor neto con deterioro cuadra con el Mayor.

## Límites conocidos (26-dic)

- ~~Un terreno enlazado a su asiento de compra cambiaba de categoría si antes se le quitaba el asiento.~~ Cerrado en la etapa 3: ese asiento no se quita y el cambio se hace con «Reclasificar».
- Si la vida útil baja a menos de lo ya transcurrido, todo el saldo se carga en el registro siguiente. El importe se ve antes de registrar.
- La falta de depreciación frena «Enviar a revisión»; el cierre no la vuelve a mirar.
