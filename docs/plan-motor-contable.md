# Plan — Motor contable (CTB-02)

| | |
|---|---|
| Objetivo | Que toda operación genere su asiento balanceado, inmutable y trazable, sin que nadie escriba cuentas a mano en ventanilla |
| Estado | v2: crítica adversarial (Opus, 10-dic) aplicada. 02a mergeada (PR #14). 02b implementada y corregida tras la revisión adversarial de código (14-dic) |
| Entregas | **CTB-02a** libro. **CTB-02b** cajas, conceptos, reglas y operaciones. Un PR cada una |
| Depende de | CTB-01, CC-01, PER-01, NUM-01, AUD-01 (mergeados) e ID-01/02 (auxiliar por persona) |
| Límite real | La primera operación en producción. Hasta entonces las tablas inmutables admiten columnas nuevas; después no se pueden rellenar |

## CTB-02a · Libro

**`app.asiento`**: `org_id`, `numero` (serie interna `AS`, se crea sola), `fecha`, `tipo`, `glosa`, `revierte_a` (único, FK compuesta), `creado_por`, `created_at`, `txid xid8`.
Tipos: ingreso, egreso, traspaso (entre cajas), ajuste, apertura, cierre, `traspaso_plan` (cambio futuro de versión del plan).

**`app.asiento_linea`**: `org_id`, `asiento_id` + `n` (únicos), `cuenta_id`, `debe`, `haber` (Bs), `importe_me`, `tc`, `centro_costo_id`, `persona_id`, `glosa`.

**Columnas que llegan con su tabla, antes de la entrega**: `asiento.operacion_id` (único) y `asiento_linea.regla_linea_id` en 02b; `asiento_linea.obligacion_id` con CXC-01. El vehículo se obtiene por la operación.

1. **Sin columna `estado`.** Anulado = existe otro asiento que lo revierte. Las tablas son 100 % inmutables: `UPDATE`, `DELETE` y `TRUNCATE` rechazados con triggers `ENABLE ALWAYS`.
2. **Debe = Haber**, mínimo 2 líneas y total > 0. Constraint trigger diferido en `asiento` **y** en `asiento_linea`: si solo estuviera en `asiento`, `SET CONSTRAINTS … IMMEDIATE` permitiría añadir una línea después del control.
3. **Los triggers son `SECURITY DEFINER` y usan `new.org_id`**, no la org del JWT. En Postgres 17 un trigger diferido corre con el rol activo en el COMMIT: con AUX, la RLS ocultaría las líneas y toda venta fallaría.
4. **No se agregan líneas después**: la línea exige `asiento.txid = pg_current_xact_id()` y `created_at = now()` (los txid pueden repetirse tras restaurar en otro servidor).
5. **Cada línea tiene Debe o Haber**, nunca ambos, y es mayor que cero.
6. **La moneda sale de la cuenta.** Cuenta en USD: exige `importe_me` ≥ 0 y `tc`; `|debe + haber − importe_me × tc| ≤ 0,005 × tc + 0,01`. Cuenta en Bs: ambos nulos. `importe_me = 0` (solo diferencia en Bs) se admite en ajuste, apertura, cierre y `traspaso_plan`.
7. **Cuenta**: siempre imputable. Además activa y del plan que rige en la fecha, salvo las exenciones:

   | | Cuenta activa | Plan vigente | Fondo vigente |
   |---|---|---|---|
   | Operación, ajuste, apertura | exige | exige | exige |
   | Cierre | exento | exige | exento |
   | `traspaso_plan` | exento | exento (cuentas de dos planes) | exento |
   | Reversión | exento | exento | exento |

8. **`requiere_auxiliar` exige `persona_id`.** El saldo de una persona es la suma de sus líneas. Con CXC-01, y antes de activar el primer plan real, se define si hace falta distinguir "por persona" de "por obligación".
9. **Una reversión es el espejo exacto** del original (mismas líneas, Debe y Haber invertidos, mismos ME, TC, persona y fondo), con `fecha >= original.fecha`. Lo verifica el trigger diferido: sin esto, `revierte_a` sería una puerta para saltarse las reglas de cuenta y fondo. Se revierte una sola vez, y una reversión no se revierte.
10. **Fecha**: periodo abierto (`FOR SHARE`) y nunca futura, por trigger. Un asiento de 2027 tecleado por error impediría activar planes ese año y no se podría borrar.
11. **Bloqueo de lo que se valida**: cuenta y fondo se leen con `FOR SHARE`; el advisory lock de `activar_plan` se toma compartido en un trigger `BEFORE` de `asiento`, antes de resolver el plan.
12. **Orden de bloqueos, para todo el motor**: plan (compartido) → periodos por fecha → cajas por id → persona y producto → series de documentos por código → serie `AS` al final. Primero todas las operaciones, después todos los asientos.
13. **Cambios en lo ya mergeado**: `activar_plan` rechaza si hay asientos con fecha igual o posterior; `desactivar_plan`, si alguna línea usa el plan; `guardar_centro_costo` y `cerrar_centro_costo`, si dejan líneas fuera de vigencia.
14. **Bitácora**: las tablas inmutables que ya guardan autor y fecha no se auditan, y `serie` no audita el avance de `ultimo` y `usada`. Estimación sin medir: lo contrario costaría ~220 MB al año de los 500 MB de Supabase gratis. Es una excepción explícita en la prueba que exige auditoría.
15. **Sin RPC pública**: `app.crear_asiento(fecha, tipo, glosa, lineas)` y `app.revertir_asiento(id, fecha, glosa)` son internas. La cuenta se indica por código.

## CTB-02b · Reglas y operaciones

1. **`caja`**: tipo (ingresos, ahorro) × moneda, con `cuenta_codigo`.
2. **`concepto`**: código, nombre, naturaleza (DEC-16), serie, fondo por defecto, si exige persona. CAT-01 agrega tarifas, roles habilitados y requisitos.
3. **`regla_contable`** por concepto y sentido, con condición opcional por moneda; **`regla_linea`**: lado, cuenta (caja o código fijo), importe (`total`, `neto`, `retencion`, `costo`, `destino`, `diferencia_cambio`), persona, fondo. Inmutables una vez usadas. Una versión nueva no puede cubrir asientos ya hechos: entre su inicio y la versión siguiente no hay asientos del concepto. La regla con moneda específica gana siempre sobre la general.
4. **Cajas y reglas guardan el código de cuenta, no su id**; se resuelve contra el plan vigente en la fecha. Si no resuelve, la operación queda pendiente con su motivo: nunca frena la ventanilla. `activar_plan` lista las reglas que no resuelven en el plan nuevo.
5. **`operacion`** (inmutable): `sentido` (entrada, salida), caja, moneda, total, `tc`, `tc_real` (FX-01), persona, vehículo, serie + número, `numero_externo` y `contingencia` (CNT-01), `revierte_a`, `corrige_a`, `motivo`, `idempotency_key` única por org, `grupo_id`, autor y fecha. La jornada de caja llega con ARQ-03, antes de la entrega.
6. **`operacion_linea`**: concepto, cantidad, precio, importe, `costo_unitario`, fondo, producto, semana, gestión. Guarda todo lo que el asiento necesitará, porque puede generarse semanas después.
7. **`operacion_retencion`**: cuenta, base, importe, respaldo. Un egreso puede tener varias.
8. **Cambio o traspaso entre cajas**: única operación con dos cajas (`caja_destino_id`, `importe_destino`). Un cobro de Bs 90 con USD 50 = HR de Bs 90 en caja Bs + cambio de USD 50 por Bs 348, unidos por `grupo_id`.
9. **Un asiento por operación**: `asiento.operacion_id` único. Un asiento con operación solo se revierte anulando la operación. Las cuentas de caja solo reciben líneas con operación, salvo apertura, reexpresión y `traspaso_plan`.
10. **Pendiente de contabilizar.** Sin plan o regla para la fecha, la operación se registra sin asiento. Pendiente = sin asiento y sin anular; anular una pendiente cancela el par, y solo se permite con fecha de su mismo mes (si no, ese mes no podría cerrarse nunca). Un periodo con pendientes no se cierra, y `operacion` lleva el mismo trigger de periodo y de fecha futura que el asiento.
11. **Saldos**: caja y arqueo salen siempre de `operacion`. Ahorro = líneas contabilizadas + operaciones pendientes de la persona.
12. **`contabilizar_pendientes()`** por lotes de ~200, en orden de fecha y creación, primero las nunca intentadas y luego las intentadas hace más tiempo (las atascadas rotan), con `SKIP LOCKED`. Supabase corta las consultas de `authenticated` a los 8 s por defecto.
13. **Primer plan**: `activar_plan` rechaza una vigencia posterior a la operación más antigua; si no, esos días quedarían sin plan para siempre.
14. Los pares de líneas en cero se omiten (letrero con costo 0).

### Decisiones de la implementación (14-dic)

- **Caja = mayor, siempre.** Antes de insertar el asiento se comprueba que la cuenta de cada caja se mueva exactamente como la operación (en USD si la caja es USD). Si la regla está mal armada, la operación queda pendiente con el motivo. Es la invariante principal del motor: toda prueba nueva de operaciones termina comparando caja contra mayor.
- **`operacion.total` es el efectivo que mueve la caja**: suma de líneas menos retenciones. Las retenciones van en un egreso de una sola línea, y su regla debe tener línea `retencion`.
- **La anulación** conserva el sentido y la serie del original, toma número nuevo y resta. Un reporte de egresos no debe contarla como ingreso.
- **Residuo de redondeo**: solo se admite si hay conversión desde USD, hasta Bs 0,05, y nunca se carga a una caja.
- **Costo de inventario siempre en Bs** (DEC-07), aunque la venta sea en USD. Vender material sin costo informado se rechaza; costo 0 explícito vale.
- **VAL-01 por fecha**: la caja no queda negativa al cierre de ningún día desde la fecha de la operación, no solo al final.
- **Cuenta de una caja**: no se cambia si ya tiene líneas en el libro, ni se asigna una que las tenga. Sí se cambia mientras solo haya operaciones pendientes (aún sin plan).
- **Idempotencia**: candado por clave antes que el del plan. Repetir la clave con otros datos es un error.
- **`activar_plan` devuelve `jsonb`** con las reglas y cajas que no resuelven en el plan nuevo. Con plan activo, una operación anterior al primer plan se rechaza.
- **`operacion_motivo`** no se audita: es un diagnóstico que se reescribe en cada intento.

### Requisitos que 02b deja a otras historias

| Historia | Requisito |
|---|---|
| AUX-01 | Un grupo (hoja + ahorro, cobro + cambio) bloquea **todas** sus cajas por id antes de la primera operación; registra todas con `p_contabilizar = false` y contabiliza después. Sin esto, dos grupos cruzados dan deadlock (reproducido) |
| OPE-02, FX-01 | Aviso o confirmación si el tipo de cambio implícito de un cambio se aleja mucho de la tasa contable: hoy se acepta Bs 348 por USD 348 |
| ROL-02 | Anular una entrada cuyo efectivo ya se gastó exige registrar antes la correcta; si no, la caja quedaría negativa |
| ARQ-03 | Sumar el saldo de caja desde la última apertura: hoy suma todas las operaciones de la caja |
| CTB-07 | Resuelto: la cuenta de la caja conserva su código entre planes ([`plan-cambio-plan.md`](plan-cambio-plan.md)) |
| FX-02 | La reexpresión de una caja en USD es un `ajuste` con `importe_me = 0` |

## Decidido, se programa después

- **CTB-03 apertura**: libro continuo y una sola apertura, por la **diferencia** contra lo ya registrado desde el 28-dic. Si no, la caja de esos días se contaría dos veces.
- **CTB-05 cierre**: reabrir un mes de una gestión cerrada obliga a revertir el asiento de cierre y rehacerlo.
- **Numeración `AS`** = orden de registro, no de fecha; el Libro Diario se lista por fecha. A confirmar con la contadora.
- **SEG-03**: los triggers `ENABLE ALWAYS` rechazan una restauración de solo datos. El respaldo debe ser completo (esquema y datos), y la restauración probada lo verifica.

## Verificación

- pgTAP: cada regla por función y por SQL directo; aislamiento entre orgs; roles.
- Con COMMIT real y rol AUX: el asiento pasa los triggers diferidos.
- Dos sesiones reales: contabilizar mientras se cierra el periodo, se activa otro plan o se cierra un fondo.
- 02b: hoja de Bs 90 y ahorro de Bs 10 en asientos separados; venta de material con 4 líneas; pago con USD 50 y vuelto; dos retenciones; contabilizar dos veces no duplica; anular deja saldo cero.

## Fuera de alcance

Vistas de libros y sumas y saldos (CTB-06), ajustes manuales (CTB-04), apertura (CTB-03), cambio de versión del plan (CTB-07), tarifas y roles por concepto (CAT-01). Condición por medio de pago: solo hay efectivo (DEC-18).
