# Plan: conciliación de auxiliares con el libro (CONC-01)

| | |
|---|---|
| Fecha | 23-dic-2026 |
| Origen | Backlog, CONC-01 (SIS-79). Cierra «Auxiliares conciliados» de EF-01 (SIS-94) |
| Rama | `feat/conciliacion`, migración `20270111250000_conciliacion.sql`, prueba `140_conciliacion` |
| Límite | 28-dic |

## Qué resuelve

El libro dice cuánto hay en cada cuenta. El detalle dice de quién es, qué se debe o cuánto material queda. Si no coinciden, el Balance General puede cuadrar y aun así estar mal. La pantalla compara los dos a una fecha y nombra el movimiento que causa la diferencia.

## Qué se compara

| Grupo | Libro | Detalle |
|---|---|---|
| Ahorros de socios | Saldo de cada cuenta de pasivo de ahorro | Suma por socio, sacada de las **operaciones** de ahorro y de la apertura |
| Cuentas por cobrar y por pagar | Saldo de cada cuenta marcada como de deuda | Suma de los saldos de sus deudas |
| Materiales | Saldo de cada cuenta de inventario | Suma del valor de los movimientos de inventario |
| Cajas y bancos | Saldo de la cuenta de cada caja | Suma de las **operaciones** de esa caja y de la apertura |

Donde se pueda, el detalle sale de una fuente distinta del asiento. Comparar el libro consigo mismo siempre cuadra y no prueba nada.

## Decisiones técnicas

1. Solo lectura. No corrige, no crea asientos y no guarda resultados.
2. Misma fecha de corte y misma moneda en los dos lados. Las cuentas en dólares se comparan en dólares y en bolivianos.
3. Causas que tiene que nombrar, con fecha, recibo o asiento e importe: operación sin asiento, línea del libro sin socio o sin deuda, importe distinto entre la operación y su asiento, y anulación registrada en un solo lado. Lo que no pueda explicar sale como «sin explicar» con su importe: nunca se esconde.
4. Una operación pendiente de contabilizar es una diferencia explicada, no un error.
5. La ven ADM y CON. La contadora ya ve Sumas y Saldos completo, así que no revela nada nuevo.
6. En Estados financieros, un renglón dice si los auxiliares coinciden a esa fecha. La contadora ve si hay o no diferencias y el enlace a esta pantalla.
7. Tope de movimientos listados por cuenta, con aviso de cuántos faltan.

## Fuera de alcance

- Conciliación con el extracto del banco (BAN-02 a 05).
- Corregir diferencias desde la pantalla: se hace con anulación o asiento manual.

## Verificación

- pgTAP: cada grupo sin diferencia y con cada causa, provocada en la prueba; corte anterior y posterior al movimiento; dólares; anulación en otra fecha; apertura; traspaso de plan de cuentas; los seis roles.
- La suma de las diferencias explicadas y sin explicar es igual a la diferencia total, siempre.
- Tiempo con 100.000 líneas de asiento.
- Pantalla a 1366 y 390 px.

## Cómo quedó

`public.conciliacion(p_corte)` (ADM y CON, solo lectura), pantalla Contabilidad > Control de saldos (se llamó Conciliación hasta el 26-dic) y un renglón «Auxiliares» en Estados financieros. Prueba `140_conciliacion` (65 casos).

### De dónde sale cada lado

Se cruzan por cuenta, movimiento (la operación o, sin operación, el asiento) y auxiliar (socio en ahorro, deuda en deudas). Diferencia = libro menos detalle.

| Grupo | Detalle | Cuentas que entran |
|---|---|---|
| Ahorros | `app.caja_movimiento` en las cajas de ahorro, con socio (la regla de `ahorro_de_persona`). La cuenta es la del asiento o, sin asiento, la de la regla del concepto. Una anulación sin asiento va a la cuenta de su original | las que `app.cuenta_reservada` marca como de ahorro |
| Deudas | `obligacion_movimiento`, restando las operaciones o asientos anulados | las de `app.cuenta_deuda` |
| Materiales | saldo: `existencia.valor` guardado; movimientos: `inventario_movimiento` | las que tienen existencias |
| Cajas y bancos | `app.caja_movimiento` | las de `app.caja` |

El lado del libro son las líneas de asiento hasta el corte.

### Reglas que no estaban en el plan

- Un movimiento y su anulación que juntos no dejan diferencia no se listan (anulado en los dos lados, o que en un lado no llegó ni uno ni otro).
- Un traspaso de plan vale en los dos lados solo si, para cada socio o deuda, no saca saldo del grupo ni en bolivianos ni en moneda extranjera. Si saca saldo, pierde o cambia el socio o pierde los dólares, es una diferencia.
- Lo que cae en una cuenta que no está en el plan o no es imputable (la regla del ahorro apunta mal) se muestra como «Sin cuenta configurada» y cuenta como diferencia.
- Una cuenta puede salir «No coincide» con diferencia total cero (por ejemplo, anotado a otro socio): el total cuadra y el detalle no.
- «Sin explicar» solo puede salir en materiales, cuando el valor guardado de un artículo no es la suma de sus movimientos.
- Se listan 20 movimientos por cuenta; se dice cuántos faltan y cuánto suman.
- El ahorro no tiene pantalla por socio a la que enlazar: enlaza al Libro Mayor o a Contabilidad.

### Qué no detecta

- El mismo error en la operación y en su asiento (importe mal tecleado, socio equivocado, tipo de cambio errado).
- Los bolivianos de una deuda en dólares (cobros, pagos y origen sin efectivo): salen del libro, porque van a la tasa histórica. Los dólares sí se comparan.
- Un ahorro contabilizado en otra cuenta de ahorro de la misma moneda: la cuenta del detalle sale del asiento.
- Cuentas fuera de los cuatro grupos y la contrapartida de cada asiento.
- Lo que solo se ve afuera: extracto del banco, conteo de efectivo o de material.

Una revaluación por tipo de cambio hecha con asiento manual saldría como «Está en el libro y no en el detalle»; hoy no hay ninguna vía que la genere.

### Verificación

- Diferencias provocadas con funciones internas (operar o anular sin contabilizar, asiento directo). Importe distinto, otro socio, línea sin deuda, regla a una cuenta fuera del plan y valor de existencia no se pueden provocar por ninguna vía: la prueba altera los datos como dueño (desactiva los disparadores `inmutable` de `asiento_linea` e `inventario_movimiento` y los de `regla_linea`) dentro de su transacción, que se revierte.
- Tiempo con 100.161 líneas de asiento, en la máquina de desarrollo: mediana 0,75 s si todo coincide, 0,91 s con 5 % de los movimientos pendientes y 0,94 s con 10 % (máximo 0,97 s). El margen bajo el segundo es chico. La función lleva `enable_nestloop = off`: el plan subestima las filas de `app.caja_movimiento`.
- Gate de UI (`web-design-guidelines` e `impeccable audit`) aplicado: sin desborde a 1366, 390 y 320 px y blancos táctiles de 44 px en Conciliación y en el enlace de Estados financieros.
