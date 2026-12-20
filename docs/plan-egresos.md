# Plan: egresos (OPE-02)

| | |
|---|---|
| Fecha | 18-dic-2026 |
| Historia | OPE-02 (Tesorería, CON, 3 puntos). Bloquea ARQ-03 y REP-04 |
| Rama | `feat/ope-02-egresos` (worktree `.claude/worktrees/egresos`) |
| Decisión | Chairman, con potestad delegada por el CTO (goal del 18-dic) |

## Objetivo

La contadora (CON) o el administrador (ADM) registra un pago en efectivo de una caja. Datos: beneficiario, concepto de egreso, fondo, glosa y respaldo. Se imprime un comprobante de egreso con número correlativo de la serie EG. El egreso nunca deja una caja en negativo, tampoco con dos egresos simultáneos. Avisa de un posible duplicado.

## Lo que ya existe (no se rehace)

- `app.registrar_operacion(jsonb)` registra la operación. Admite `sentido = 'salida'`, retenciones (`operacion_retencion`), fondo por línea e idempotencia por `idempotency_key`.
- El trigger `operacion_saldo` rechaza un egreso que deja la caja en negativo en cualquier día desde su fecha («saldo insuficiente en la caja …»). Bloquea la caja (orden de bloqueo de `docs/arquitectura.md` §5), así que dos egresos simultáneos se serializan (T06).
- La naturaleza `egreso` ya existe en `app.concepto`. El asiento de egreso sale de la regla del concepto.
- Impresión: `app.impresion` y `imprimir_recibos` (hoy solo HR y AH).

## Decisiones

1. **Beneficiario.** Va una persona registrada (`persona_id`) o un texto libre (`beneficiario`), nunca ambos y nunca ninguno. Muchos pagos van a gente que no es socio ni proveedor registrado, por ejemplo un servicio de tiqueo. Obligar a darlos de alta frena la caja.
2. **Detalle del egreso.** Tabla nueva `app.operacion_detalle (org_id, operacion_id pk, beneficiario text, glosa text not null, respaldo text)`. Es append-only, como la operación, y queda auditada por el trigger de bitácora. El nombre es genérico porque OPE-01 (otros ingresos de la contadora) la reutiliza. Por eso no se agregan columnas a `app.operacion`.
3. **Respaldo.** Texto obligatorio con el número de factura o recibo, o «sin respaldo» escrito a propósito. El comprobante impreso firmado es el respaldo físico. No se suben archivos en el MVP.
4. **RPC pública** `public.registrar_egreso(p_clave text, p_datos jsonb, p_aceptar_duplicado boolean default false) returns jsonb`. Roles: `exigir_rol('CON','ADM')`.
   - Datos: `caja`, `concepto` (de naturaleza `egreso`, habilitado para el rol), `importe`, `fondo` opcional, `persona_id` o `beneficiario`, `glosa` y `respaldo`. Sin retenciones: la contadora respondió el 17-dic que el sindicato no las hace. El motor conserva la capacidad.
   - `fondo` viaja siempre: null significa «sin fondo». Si el concepto tiene fondo, la RPC rechaza null y pide recargar los datos.
   - Fecha = `app.hoy()`, sin elegirla: la fecha contable editable llega con ARQ-03.
   - Llama a `app.registrar_operacion` con `sentido = 'salida'`.
   - Devuelve `{operacion_id, serie, numero, total, duplicado: false}`.
   - Repetir la misma clave con los mismos datos devuelve el mismo egreso (idempotencia del motor).
5. **Posible duplicado.** Un egreso no anulado del mismo día, misma caja, mismo concepto y mismo beneficiario (misma `persona_id` o mismo texto sin distinguir mayúsculas, acentos ni espacios). En ese caso la RPC devuelve `{duplicado: true, previo: {serie, numero, total, creado_por_email}}` sin registrar nada, salvo `p_aceptar_duplicado = true`. La UI muestra el previo y pide confirmar. Es un aviso, no un bloqueo.
6. **Serie EG** con concepto(s) de egreso de esa serie. El número inicial lo fija CFG-01. En demo y en tests: EG desde 0 con datos ficticios.
7. **Impresión.** Comprobante de egreso en hoja completa con layout propio del sistema, porque la contadora no entregó formulario preimpreso de egreso. Contenido: número EG, fecha, caja, beneficiario, concepto, fondo, glosa, respaldo, importe, monto en letras (`src/lib/letras.ts`), y firmas «Entregué conforme» y «Recibí conforme». `imprimir_recibos` se amplía a EG (1 línea, total > 0). El original sin sello y las copias con COPIA, como HR y AH.
8. **Pantalla `/egresos`** (CON/ADM; AUX se redirige como en `/socios`).
   - Formulario: caja, concepto, importe, fondo, beneficiario (buscador de personas reutilizando `CajaBusqueda` o texto libre), glosa, respaldo.
   - Lista de los egresos del día con reimpresión.
   - Saldo de la caja elegida antes de confirmar. Se lee de `caja_saldo`; no se suma entre cajas.
   - Envío con la misma máquina de estados que `/cobrar`: `edicion|enviando|pendiente|hecho`, clave estable, Reintentar con la misma clave.
   - El envío sin respuesta se guarda en `sessionStorage`, atado al usuario, y sobrevive a F5 y a una sesión vencida. Al volver, la pantalla pregunta al servidor por la clave (`egreso_por_clave`). «Descartar» solo aparece cuando el servidor respondió que no está registrado.
   - Menú: «Egresos».
9. **Fuera de alcance.** Egresos por banco (BAN-*), cheques, anulación (ROL-02, PR aparte), adjuntar archivos, egresos en USD. La caja USD existe en el modelo, pero la UI del MVP ofrece las cajas BOB; el motor ya valida la moneda.

## Pasos

1. Migración `20261222100000_egresos.sql`: `app.operacion_detalle` (RLS por org, bitácora, inmutable), vista `public.v_egresos` (security_invoker; día, caja, número, beneficiario, concepto, fondo, total, anulado), `public.registrar_egreso`, ampliación de `imprimir_recibos` y `recibos_de_grupo` (o una función hermana) a EG.
2. pgTAP `100_egresos.test.sql`, independiente de la fecha:
   - registra y numera;
   - saldo insuficiente;
   - beneficiario: ni ambos ni ninguno;
   - concepto que no es egreso → error;
   - AUX → 42501;
   - duplicado avisa y no registra, y con aceptar registra;
   - idempotencia con la misma clave;
   - fondo por defecto del concepto;
   - otra org no ve nada.
3. Script de concurrencia: dos egresos simultáneos cuya suma supera el saldo; uno pasa y el otro da «saldo insuficiente».
4. `demo.sql`: serie EG, dos conceptos de egreso ficticios con regla (debe gasto, haber caja), un egreso de ejemplo.
5. UI: `src/app/(app)/egresos/` (page, acciones con `exigirRol("CON","ADM")`, validación en `src/lib/egresos-entrada.ts` con test), comprobante en `src/components/recibos-impresos.tsx` o un componente hermano.
6. Verificación de la pantalla con Playwright headless a 1366, 1024 y 760: registrar, duplicado, saldo insuficiente, imprimir y reimprimir (COPIA).

## Verificación (criterios de cierre)

- `pnpm typecheck && pnpm lint && pnpm test && pnpm build` pasan.
- `supabase test db` pasa, más los scripts de concurrencia, `supabase db lint --fail-on warning` y `supabase issues --type security --fail-on warning`.
- Los gates de la regla 2 son los de un cambio sensible (dinero e input del usuario): `/code-review` + ponytail + security + Opus + gate de UI. Codex: no verificado (sin cuota).
- La captura del comprobante en PDF muestra el monto en letras correcto y las firmas.

## Trampas

- El aviso de duplicado se evalúa dentro de la transacción después de bloquear la caja. Si no, dos envíos simultáneos con claves distintas pasan ambos el chequeo.
- La normalización del beneficiario libre va en SQL, no en el cliente.
- El concepto debe ser de naturaleza `egreso` y de la serie EG. El motor ya exige que la serie sea coherente.
- No reintroducir la función por fila con `SET search_path` (lección de la caja diaria): las lecturas por lote van en vistas security_invoker.
