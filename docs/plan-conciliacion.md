# Plan: conciliación de auxiliares con el libro (CONC-01)

| | |
|---|---|
| Fecha | 23-dic-2026 |
| Origen | Backlog, CONC-01 (SIS-79). Cierra «Auxiliares conciliados» de EF-01 (SIS-94) |
| Rama | `feat/conciliacion`, migración `20270120100000_conciliacion.sql`, prueba `140_conciliacion` |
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
