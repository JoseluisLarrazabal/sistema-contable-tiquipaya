# Plan — Caja diaria con saldo por caja

| Campo | Valor |
|---|---|
| Fecha | 15-dic-2026 |
| Estado | En curso (rama `feat/caj-caja-diaria`) |
| Historias | Base de REP-04 (caja diaria) y ARQ-04 (movimientos por usuario); prepara ARQ-03 / ARQ-01/02 / ARQ-05 |
| Origen | Corrección 1 del CTO a la propuesta A (14-dic): el saldo se muestra **separado por caja**; nunca se suman ingresos y ahorro (ni Bs y USD) |

## Objetivo

La contadora (CON) y el administrador (ADM) ven, para un día, cada una de las 4 cajas (ingresos Bs, ingresos USD, ahorro Bs, ahorro USD) con saldo inicial, entradas, salidas y saldo final en la moneda de la caja, y el detalle de los movimientos de cada caja. Es la vista que después usa el arqueo (esperado = saldo inicial + entradas − salidas).

## Decisiones

1. **Sin tabla de jornada en este PR.** El saldo del día se deriva de `app.operacion` (inmutable) por fecha contable. La apertura y el cierre de jornada (ARQ-03, ARQ-05) llegan con el arqueo: el cierre del arqueo de una caja y fecha bloqueará nuevas operaciones de esa caja en esa fecha. No se bloquea hoy a ventanilla por falta de apertura.
2. **Una sola fórmula de saldo.** El delta de una operación sobre una caja es el de `app.caja_saldo` y `app.caja_dia_negativo`: entrada +total, salida −total, traspaso recibido +importe_destino, y la anulación con signo opuesto. Vive en la vista `security_invoker` `app.caja_movimiento` (union all origen/destino) que usan las tres; no se copia la expresión. **No** en funciones por fila con `SET search_path` (Postgres no las inlinea: 894 ms frente a 14,5 ms con 30 mil operaciones, medido el 18-dic).
3. **Columnas del día.** Entradas = operaciones del día cuya dirección base suma a la caja (entrada o traspaso recibido), netas de sus anulaciones del mismo día; salidas = ídem para la dirección que resta (salida o traspaso enviado). Una venta anulada el mismo día queda en cero y aparece marcada en el detalle. **Anulaciones previas** = efecto con signo de anular hoy operaciones de días anteriores (columna aparte para que entradas y salidas nunca salgan negativas).
4. **Saldo inicial** = suma de deltas con fecha < día. **Saldo final** = inicial + entradas − salidas + anulaciones previas. Invariante probado: el saldo final de hoy = `app.caja_saldo` cuando no hay operaciones con fecha futura.
5. **Montos en la moneda de la caja**; nunca un total que mezcle cajas o monedas.
6. **Roles**: CON y ADM. AUX sigue con «Últimos cobros del turno».
7. El saldo inicial distinto de cero del primer día lo registra CFG-01 como operación (no se teclea un saldo suelto).

## Pasos

1. Migración `supabase/migrations/20261218100000_caja_diaria.sql`:
   - función o vista común del delta por caja (decisión 2) y `caja_saldo` / `caja_dia_negativo` reescritas sobre ella, sin cambiar sus firmas ni su seguridad;
   - `public.caja_diaria(p_fecha date)` → jsonb o tabla: por caja activa de la org: id, código, nombre, tipo, moneda, saldo_inicial, entradas, salidas, anulaciones_previas, saldo_final;
   - `public.movimientos_caja(p_caja uuid, p_fecha date)` → filas: hora (creado_en en America/La_Paz), serie y número, concepto (primera línea o resumen), placa y titular si hay, entrada, salida, usuario, anulada/anulación, id de operación;
   - SECURITY DEFINER, `search_path=''`, `app.exigir_rol` CON/ADM, org de `app.org_actual()`, fecha null = `app.hoy()`, caja de otra org = P0002.
2. Tests pgTAP `supabase/tests/database/99_caja_diaria.test.sql`: cuatro cajas separadas, cobro HR + AH cae en cajas distintas, anulación del mismo día neta cero, traspaso entre cajas, salida, días anteriores en el saldo inicial, invariante con `caja_saldo`, roles (AUX 42501), otra org.
3. Pantalla `/caja` (menú «Cajas y arqueo»): selector de fecha (hoy por defecto, no futura), 4 tarjetas separadas por caja con inicial, entradas, salidas y final; al elegir una caja, su tabla de movimientos. Estilo de la propuesta A (tokens de `globals.css`), sin total general.
4. Demo: `supabase/demo.sql` deja al menos un movimiento en cada caja de BOB.

## Verificación

- `pnpm typecheck`, `pnpm lint`, `pnpm test`, `pnpm build`.
- `supabase test db`, `supabase db lint --fail-on warning`, `supabase issues --type security --fail-on warning` en un stack propio.
- Chrome sin cabeza: `/caja` a 1366 y 1024 tras un cobro de demo; capturas.
- Gates: `/code-review`, ponytail, seguridad (lectura de datos de personas y dinero) y gate de UI.

## Trampas

- Fecha contable (`operacion.fecha`) ≠ hora de creación: el día se filtra por `fecha`; la hora mostrada es `creado_en`.
- `revierte_a` no nulo es la anulación: se muestra junto a la original, no como venta nueva.
- Traspasos USD→BOB: el destino recibe `importe_destino`, no `total`.
