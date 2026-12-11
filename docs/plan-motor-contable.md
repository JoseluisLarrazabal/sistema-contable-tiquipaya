# Plan — Motor contable (CTB-02)

| | |
|---|---|
| Objetivo | Que toda operación genere su asiento balanceado, inmutable y trazable, sin que nadie escriba cuentas a mano en ventanilla |
| Estado | En diseño. Se critica (Opus) antes de programar: el libro es lo más caro de cambiar |
| Entregas | **CTB-02a** libro (asiento y líneas). **CTB-02b** reglas, cajas, conceptos y operaciones. Un PR cada una |
| Depende de | CTB-01, CC-01, PER-01, NUM-01, AUD-01 (mergeados) e ID-01/02 (auxiliares por persona y vehículo) |

## CTB-02a · Libro

**`app.asiento`**: `numero` (serie interna `AS`, se crea sola), `fecha`, `tipo` (ingreso, egreso, traspaso, ajuste, apertura, cierre), `glosa`, `revierte_a` (único), `creado_por`, `created_at`, `txid`.

**`app.asiento_linea`**: `asiento_id`, `n`, `cuenta_id`, `debe`, `haber` (Bs), `importe_me`, `tc`, `centro_costo_id`, `persona_id`, `vehiculo_id`, `glosa`.

Decisiones:

1. **Sin columna `estado`.** Anulado = existe otro asiento que lo revierte. Una sola fuente de verdad y las tablas quedan 100 % inmutables: `UPDATE`, `DELETE` y `TRUNCATE` siempre rechazados, con triggers `ENABLE ALWAYS`.
2. **Debe = Haber** con constraint trigger diferido sobre `asiento` (no solo sobre las líneas): un asiento sin líneas también se rechaza. Mínimo 2 líneas y total mayor que cero.
3. **No se agregan líneas después.** `asiento.txid = pg_current_xact_id()`; una línea solo entra en la misma transacción que su asiento. Sin esto, SQL directo podría añadir dos líneas balanceadas a un asiento viejo.
4. **Cada línea tiene Debe o Haber, nunca ambos**, y es mayor que cero.
5. **Moneda sale de la cuenta**, no se repite en la línea. Cuenta en USD: exige `importe_me` y `tc`, y `debe + haber` = `importe_me × tc` con tolerancia de Bs 0,05 por el residuo de redondeo. Cuenta en Bs: ambos nulos. Excepción: en `ajuste`, `importe_me = 0` (diferencia de cambio).
6. **Cuenta válida**: imputable, activa y del plan que rige en `asiento.fecha`. No se exige en reversiones, que usan las cuentas del original.
7. **`requiere_auxiliar` exige `persona_id`.** El saldo de un socio es la suma de sus líneas; no hay segundo libro.
8. **Fondo vigente en la fecha** del asiento, si la línea lo lleva. Tampoco se exige en reversiones.
9. **Periodo abierto** en la fecha del asiento, por trigger y con `FOR SHARE`, para cualquier vía de escritura.
10. **Plan de cuentas**: contabilizar toma en modo compartido el advisory lock de `activar_plan`, en una sentencia previa a resolver el plan. `activar_plan` rechaza si hay asientos con fecha igual o posterior; `desactivar_plan` rechaza si alguna línea usa el plan; `cerrar_centro_costo` rechaza si deja líneas fuera de vigencia.
11. **Reversión**: `app.revertir_asiento(id, fecha, glosa)` invierte las líneas. Un asiento se revierte una sola vez y una reversión no se revierte: se registra de nuevo.
12. **Bitácora**: `asiento` se audita; `asiento_linea` no. Es inmutable, su autor está en el asiento y duplicarla gastaría el límite de 500 MB de Supabase gratis. Excepción explícita en la guarda de pruebas.
13. **Sin RPC pública**: `app.crear_asiento(fecha, tipo, glosa, lineas jsonb)` es interna. Las líneas identifican la cuenta por **código**. ADM y CON leen por vistas; AUX no ve asientos.

## CTB-02b · Reglas y operaciones

1. **`caja`**: tipo (ingresos, ahorro) × moneda, con `cuenta_codigo`. Cuatro cajas.
2. **`concepto`**: código, nombre, naturaleza (DEC-16), serie, fondo por defecto. CAT-01 le agrega tarifas, roles habilitados y requisitos.
3. **`regla_contable`** por concepto, versionada y con vigencia; condición opcional por moneda y medio de pago. **`regla_linea`**: lado, cuenta (`caja` o código fijo), importe (`total`, `neto`, `retencion`, `costo`), si lleva persona, fondo.
4. **Las reglas y las cajas guardan el código de cuenta, no su id.** Se resuelve contra el plan vigente en la fecha. Si v1 conserva los códigos bien usados, la mayoría de las reglas sobrevive al cambio de plan, y reimportar un borrador no rompe nada.
5. **`operacion`**: fecha, concepto(s) en `operacion_linea`, persona, vehículo, **una** caja, **una** moneda, **una** serie y número, TC, total, `idempotency_key` única por org, `grupo_id`. Inmutable; anulada = tiene operación que la revierte.
6. **Pendiente de contabilizar.** El sistema se entrega vacío: si no hay plan o regla para la fecha, la operación se registra igual, sin asiento. `contabilizar_pendientes()` los genera después, una sola vez por operación. Un periodo con operaciones pendientes no se cierra.
7. Cambiar una regla no altera asientos anteriores: cada asiento guarda las cuentas resueltas y la regla usada.

## Verificación

- pgTAP: cada decisión por SQL directo y por función; aislamiento entre orgs; roles.
- Dos sesiones reales: contabilizar mientras se cierra el periodo, y mientras se activa otro plan.
- Hoja de Bs 90 y ahorro de Bs 10 en asientos separados; venta de material con 4 líneas; cobro en USD; reversión deja saldo cero.

## Fuera de alcance

Libros y sumas y saldos (CTB-06), ajustes manuales (CTB-04), apertura (CTB-03), traspaso v0→v1 (CTB-07), tarifas y roles por concepto (CAT-01).
