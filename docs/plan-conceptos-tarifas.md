# Plan: conceptos, tarifas y reglas desde la pantalla (CFG-01b)

| | |
|---|---|
| Fecha | 19-dic-2026 |
| Historia | CFG-01, parte B. Continúa [`plan-configuracion-inicial.md`](plan-configuracion-inicial.md) |
| Rama | `feat/cfg-01b-conceptos` |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

## Objetivo

La contadora crea un concepto, elige su cuenta, pone el precio y lo deja listo para cobrar. No necesita saber cómo se arma un asiento.

## Decisiones

1. **Regla sencilla.** La pantalla pide una sola cuenta. El sistema arma la regla: en una entrada, Debe caja y Haber cuenta; en una salida, al revés. Cubre ingresos, ahorros y egresos.
   - Una regla de más líneas (materiales con costo, traspasos) se muestra, pero no se edita aquí. La crean INV-01 y BAN-01.
2. **Precio y reparto en un solo paso.** `guardar_tarifa` recibe el reparto por fondo. Si la regla vigente reparte, el reparto nuevo es obligatorio y tiene que sumar el precio. Las dos versiones quedan con la misma fecha, en una sola transacción.
3. **Solo CON cambia precios** (contadora, 17-dic). ADM los ve.
4. **Precio estable.** Un concepto se puede marcar como de precio estable. Cambiar su precio pide una confirmación aparte, y la base la exige.
5. **Uso del concepto.** Hoja, ahorro, nivelación y frecuencias se eligen en la ficha (`fijar_uso_concepto`). La pantalla ofrece los usos que acepta la base.
6. Precio y regla rigen desde una fecha. La pantalla muestra el historial y lo programado.

7. **Revisión (20-dic).** La cuenta que exige persona pide persona en el concepto y en la regla; con precio en Bs no valen las cuentas en dólares (la pantalla no las ofrece). `guardar_concepto` no quita «pedir persona» ni pasa a precio mientras una regla viva o programada lo impida. Cambiar la cuenta con una versión posterior de otra cuenta pide confirmación (`p_confirmar`, mismo patrón que el precio estable). El reparto se compara línea por línea con el precio y `guardar_tarifa` no iguala repartos distintos entre líneas. «Quién puede cobrarlo» (Solo Contabilidad / Contabilidad y Administración / También ventanilla) conserva los roles actuales, también si no son ninguno de los tres.

## Pantallas

- `/configuracion/conceptos`: lista con código, nombre, serie, precio de hoy, cuenta y lo que falta para poder cobrar.
- `/configuracion/conceptos/nuevo` y `/configuracion/conceptos/[codigo]`: datos, cuenta, precio con reparto, uso e historial.

## Fuera de alcance

Importar conceptos desde un archivo. Se agrega cuando CAT-02 esté entregado, si cargarlos a mano resulta largo.

## Verificación

- pgTAP: precio y reparto atómicos, reparto que no suma, ADM sin permiso de precio, precio estable sin confirmar, regla armada igual a la escrita a mano.
- Navegador, sobre una base vacía con plan ficticio: crear el concepto de hoja con reparto entre cinco fondos, cobrar una hoja y ver su asiento.
- Gates: `/code-review`, seguridad, Opus y UI.
