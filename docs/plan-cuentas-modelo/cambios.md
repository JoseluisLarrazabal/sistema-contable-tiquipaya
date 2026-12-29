# Plan de cuentas V1.1: revisión de la propuesta V1.0 del CEO

Base: «Plan de cuentas integral», V1.0 del CEO (18-dic-2026, 40 págs., fuera del repo). Reemplaza al borrador anterior de dirección técnica (196 filas).
La V1.0 se adopta completa: estructura, nombres y cuentas. Esta lista es lo único que cambia y lo que hay que aprobar. **Nada está aprobado por la contadora todavía** (DEC-26).

## Qué se comprobó de la V1.0

- 262 cuentas: 79 de activo, 39 de pasivo, 9 de patrimonio, 49 de ingreso, 7 de costo y 79 de gasto. 155 base y 107 condicionales. Coincide con la portada.
- Códigos únicos y todos con su grupo.
- Cuadran los totales del balance histórico, el flujo de caja de abril, el reparto de la hoja (90) y el ejemplo de costo promedio.

## Qué se corrige

### 1. Seis códigos que ya significaban otra cosa

El propio documento pide no reutilizar códigos (pág. 4). Estos seis existían en el sistema actual con otro significado. Quien los escriba de memoria registraría en la cuenta equivocada.

| Código V1.0 | Antes era | En la V1.0 pasaba a ser | Código V1.1 |
|---|---|---|---|
| `2120102` | Garantías de departamentos | Préstamos por pagar M/E corto plazo | `2120105` |
| `2120201` | Devolución de préstamos | Intereses por pagar M/N | `2120203` |
| `1130901` | Bienes de uso y llantas | Deterioro de inventarios | `1130902` |
| `6111004` | Comité electoral | Multas y sanciones ATT | `6111006` |
| `6130101` | Intereses de préstamos | Otros gastos varios | `6130103` |
| `6130102` | Préstamo por nivelación | Gastos de compra de terreno | `6130104` |

Los seis códigos viejos quedan sin usar. Los demás códigos que coinciden con el sistema actual conservan su significado.

### 2. Dos cuentas que faltaban

| Código | Cuenta | Por qué |
|---|---|---|
| `1110107` | Caja de ahorros de socios M/E | La V1.0 tiene el pasivo en dólares (`2140102`), pero no la caja. El arqueo cuenta cuatro cajas separadas |
| `1110108` | Efectivo de terceros en custodia M/E | Hay dos pasivos de custodia, en Bs y en $us, y una sola cuenta de activo. `1110106` queda para bolivianos |

Las dos quedan inactivas, como sus pasivos.

### 3. Cuentas que se activan

`1110105` Caja de ahorros de socios M/N pasa de condicional a base. La condición era que existiera una caja física separada, y existe: el ahorro tiene su propia caja, su recibo y su arqueo.

`6410101` Faltantes de caja reconocidos y `4310103` Sobrantes de arqueo/inventario reconocidos pasan a activas (21-dic): son las cuentas por defecto del ajuste de arqueo del cierre del día y así funcionan sin un paso manual. `1110303` Fondos bancarios de ahorro separados pasa a activa (23-dic): el CEO pidió un banco de ahorros aparte.

### 4. Datos que la V1.0 no traía y el sistema necesita

- **Rubro** de estados financieros en cada cuenta. Primera propuesta: el subgrupo. Las diferencias de cambio comparten rubro para mostrar el neto.
- **Auxiliar por persona** en 45 cuentas (socios, proveedores, trabajadores, inquilinos, prestamistas).
- **Moneda**: las 16 cuentas M/E van en dólares; el resto, en bolivianos.
- **Grupos inactivos**: un grupo sin cuentas activas también queda inactivo. El sistema lo exige para activar el plan.

### 5. Activos fijos, según las reglas del CEO (26-dic)

Nuevas: `1240111` (depreciación acumulada de obras complementarias del Edificio Múltiple), `6210108` (vehículos propios) y `6210109` (otros activos fijos). `1240101` a `1240110` y `6210101` a `6210107` toman los nombres del documento; los códigos no cambian. Se encienden las cuentas de su tabla de correspondencia, `1230303`, `4310102` y `6410106`. Intangibles y deterioro siguen apagados. Detalle en [`../plan-activos-reglas-ceo.md`](../plan-activos-reglas-ceo.md).

## Qué cambia frente a nuestro borrador

| Tema | Borrador | V1.1 |
|---|---|---|
| Nivelación de hojas | Siempre bajaba una CxC | Ingreso al cobrar: `4110102` si es de la gestión actual, `4110104` si es de una pasada (regla del CEO, 28-dic-2026). Ya no se reconocen CxC de hojas |
| Hojas cobradas antes del 1-ene | No estaba | Anticipo (`2150101`), si la contadora lo confirma (DEC-24) |
| Cuota mortuoria | Dinero de terceros | Gasto (`6120104`), por validar |
| Excedente de cooperativa | Dinero de terceros | Traspaso, según el destino del dinero |
| Costo de venta y diferencia de cambio | Clases 5 y 7 | Clase 5; ganancia en 4 y pérdida en 6 |

El destino de cada concepto de ingreso y egreso está en [`mapa_conceptos.csv`](mapa_conceptos.csv).

## Qué falta en el sistema para cumplir la V1.0

| Pedido | Hoy | Dónde se sigue |
|---|---|---|
| Repartir la hoja de Bs 90 en cinco fondos (57/18/3/6/6) | Un solo fondo por concepto | CC-01, valores en DEC-25. Antes del primer asiento de hojas en producción |
| La nivelación va a su propia cuenta | El cobro de semanas usa un solo concepto | Nivelación (KAR-03): concepto propio |
| Ganancia y pérdida por cambio en cuentas distintas | Una cuenta para los dos signos | FX-02 |
| Anticipos de fin de año | Ya se puede, con dos vigencias de la regla | DEC-24. El pase a ingreso es un asiento de ajuste (CTB-04) |

## Puntos donde la V1.0 no coincide con las respuestas de la contadora

- **Numeración de recibos (pág. 28).** La V1.0 dice que los recibos reinician cada 1 de enero. La contadora confirmó el reinicio de los asientos; qué otras series reinician está pendiente. El recibo de hoja viene preimpreso con numeración continua. Se mantiene configurable y continuo por defecto.
- **Cuentas por predio.** Los terrenos y edificios tienen cuenta propia, aunque el documento pide no crear una cuenta por cada bien. Se deja así porque el balance actual los muestra separados. Los bienes nuevos van por auxiliar.

## Preguntas para la contadora

Las urgentes están en Linear:

1. **DEC-24.** Hojas y frecuencias cobradas antes del 1 de enero: ¿ingreso o anticipo?
2. **DEC-25.** Reparto de la hoja por fondo para 2027, nivelación y otros ingresos.
3. **DEC-26.** Los cambios de esta página, qué cuentas inactivas necesita desde el 28-dic y de quién es el dinero del FAS, el seguro social, el Pro-Canastón adicional, la cuota mortuoria, los aportes de línea y el derecho de trabajo.

Pueden esperar a enero:

4. Tipo de cambio: qué cotización del BCB, qué fecha y qué saldos se ajustan al cierre (DEC-08).
5. Activos: base de medición, vida útil y si las llantas son para la venta o para uso propio.
6. Planilla: aportes, aguinaldo y formato de finiquito (DEC-09).
7. Rubros y subtotales del informe a las bases.
