# Plan: otros ingresos y reposición (OPE-01, AUX-03) con recibo de ingreso (COM-01)

| | |
|---|---|
| Fecha | 19-dic-2026 |
| Historias | OPE-01 (CON, 2), AUX-03 (AUX, 2), parte de COM-01 (recibo de ingreso) |
| Rama | `feat/ope-01-ingresos` (worktree `.claude/worktrees/ingresos`) |
| Decisión | Chairman, con potestad delegada por el CTO (goal del 18-dic) |

## Objetivo

Cobrar en efectivo cualquier concepto que no sea hoja, ahorro, nivelación, frecuencia ni material: afiliaciones, alquileres, garantías, cambio de herramienta, reposiciones y el saldo inicial de caja. Sale un recibo correlativo y su asiento según la regla del concepto. Ese mismo recibo sirve para nivelación y frecuencias, que hoy no tienen formato.

## Lo que ya existe (no se rehace)

- `app.registrar_operacion(jsonb)`: operación, tarifa, regla, fondo por línea, idempotencia y bloqueos.
- `app.operacion_detalle`: pagador en texto, glosa y respaldo. Se hizo genérica para esto.
- Pantalla de egresos: formulario, aviso de duplicado, envío que sobrevive a una recarga (`egreso-estado.ts`, `egreso-pendiente.ts`), comprobante impreso.
- `concepto.roles_habilitados` y la restricción `concepto_aux_solo_venta`: AUX solo cobra conceptos con tarifa.

## Decisiones

1. **RPC** `public.registrar_ingreso(p_clave text, p_datos jsonb, p_aceptar_duplicado boolean default false)`, para CON, ADM y AUX. Cada concepto decide qué rol lo cobra.
   - Datos: `caja`, `concepto`, `cantidad` (entero de 1 a 999, 1 por defecto), `importe`, `fondo`, pagador, `glosa` y `respaldo`.
   - Fecha = `app.hoy()`.
2. **Importe.** Concepto de importe libre: lo escribe la persona y la cantidad es 1. Concepto con tarifa: lo calcula la base; `importe` es el total que vio la persona. Si la tarifa cambió, se rechaza con el hint `recargar`, como el fondo en egresos.
3. **Conceptos admitidos.** Naturaleza `ingreso_libre`, `ingreso_restringido`, `pasivo_tercero`, `garantia` o `aporte_patrimonial`, activos y sin `uso`. Se rechazan:
   - `ahorro`: tiene su caja y su recibo (AHO-01);
   - `material`: descuenta existencias (AUX-04/05);
   - `cobro_cxc`: se aplica a una deuda (CXC-02);
   - `egreso`, `traspaso` y los que tienen `uso`: tienen su propia pantalla.
4. **Pagador.** Exactamente uno: vehículo (paga su titular vigente), persona registrada o nombre en texto. Si el concepto exige persona, el texto no alcanza. Con vehículo, la operación guarda `vehiculo_id` y `persona_id`.
5. **Glosa opcional.** Vacía, se guarda el nombre del concepto (limpio de caracteres invisibles y recortado a 500; «Ingreso» si queda vacío). **Respaldo opcional**: el recibo lo emite el sindicato.
6. **Cajas de ingresos en bolivianos.** Si hay una sola, la pantalla no la pregunta.
7. **Posible duplicado.** Mismo día, caja, concepto y pagador, sin anular. Con vehículo o persona, es el mismo pagador si coincide el vehículo o la persona resuelta (un titular con dos vehículos, o cobrado por vehículo y por persona, también avisa); con un nombre escrito, el nombre sin mayúsculas ni acentos. Es un aviso con confirmación, igual que en egresos. A AUX el aviso no le muestra el correo del compañero que registró el previo.
7.b **Fondo.** Solo el concepto de importe libre deja elegir fondo; con tarifa se aplica el del concepto para todos los roles y la pantalla no ofrece el selector (el servidor rechaza otro con el hint `recargar`). El recibo imprime el fondo que usó el asiento: si la regla reparte entre varios fondos, o no lleva fondo al libro, no imprime ninguno. La misma clave con otro fondo se rechaza.
8. **Serie.** La del concepto, nunca HR, AH, EG ni AS. La demo usa IN para otros ingresos y MV para reposición.
9. **AUX-03 sin existencias.** La reposición es un concepto con tarifa habilitado para AUX. El descuento de existencias llega con INV-01.
10. **AUX y el detalle.** AUX no lee `operacion_detalle` hoy. Se le permite leer solo el detalle de los ingresos que registró. Sigue sin ver egresos. `imprimir_recibos` rechaza a AUX las operaciones con detalle que no registró él (por UUID); las hojas, ahorros, nivelaciones y frecuencias, que no tienen detalle, siguen igual.
11. **Recibo de ingreso.** `imprimir_recibos` admite toda entrada de una línea que no sea HR ni AH, incluidas NV y FR, que no tienen detalle. Formato propio, hermano del comprobante de egreso: número, fecha y hora, «Recibí de», placa y línea si hay vehículo, concepto, cantidad, precio, importe, monto en letras, periodo si lo tiene (gestión o semana), fondo, glosa, y firmas «Recibí conforme» y «Entregué conforme». AUX imprime entradas, nunca salidas. Sello COPIA y ANULADO como los demás.
12. **Pantalla `/ingresos`**, menú «Otros ingresos», para los tres roles. Cada rol ve solo sus conceptos. La lista del día muestra lo propio a AUX y todo a CON y ADM. Sin saldos para AUX.
13. **Código común con egresos.** La máquina de estados y el guardado del envío pendiente se comparten: se renombran a algo neutral y reciben la llave como parámetro. No se copian. La llave guardada de egresos no cambia.
14. **Saldo inicial de caja.** Es un concepto `aporte_patrimonial` de importe libre, solo CON y ADM. Sin pantalla especial.

## Fuera de alcance

Dólares, banco, varias líneas por recibo, anulación (la trae `feat/arq-anulacion-arqueo`; el botón se conecta al rebasar), ahorro sin hoja (AHO-01) y la impresora térmica.

## Pasos

1. Migración `20261228100000_ingresos.sql`: `registrar_ingreso`, `ingreso_por_clave`, vista `v_ingresos` (security_invoker), política de lectura del detalle para AUX e `imprimir_recibos`, desde el cuerpo de main.
2. pgTAP `107_ingresos.test.sql` y `concurrencia_ingresos.sh` (dos envíos iguales a la vez con claves distintas: uno registra, el otro avisa; la misma clave dos veces: un recibo), también en el CI.
3. `demo.sql`: series IN y MV, cinco conceptos ficticios con regla y tarifa, entre ellos reposición para AUX y saldo inicial.
4. Pantalla, validación con pruebas y recibo impreso.
5. Recorrido en el navegador a 1366 y 760.

## Verificación

- pgTAP completo, todos los scripts de concurrencia, `db lint`, `issues`, typecheck, lint, test, build y `db:demo` dos veces.
- Cada regla de las decisiones 2, 3, 4, 10 y 11 tiene una prueba que falla sin ella.
- Captura del recibo de una afiliación, de una reposición, de una nivelación y de una frecuencia.

## Trampas

- El precio se compara dentro de la transacción, después de bloquear el concepto.
- Con vehículo, el titular se resuelve dentro de la RPC y se vuelve a comprobar tras el bloqueo. Un vehículo sin titular o dado de baja se rechaza con un mensaje claro.
- El orden de bloqueo es el de `docs/arquitectura.md` §5.
- Ninguna otra rama abierta redefine `imprimir_recibos`. Si eso cambia, se avisa antes de fusionar.
