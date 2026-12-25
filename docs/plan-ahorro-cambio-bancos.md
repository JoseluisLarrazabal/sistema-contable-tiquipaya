# Plan: ahorro sin hoja, tipo de cambio y bancos (AHO-01, FX-01, BAN-01)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Historias | AHO-01 (SIS-21, 3), FX-01 (SIS-29, 2), BAN-01 (SIS-28, 3) |
| Rama | `feat/ahorro-cambio-bancos` |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic). Lo pendiente de la contadora está al final, con su valor por defecto |

## Objetivo

- La contadora registra un ahorro sin que el socio compre una hoja, con su recibo AH.
- Toda operación en dólares usa la tasa contable de su día, una sola por fecha, con fuente y evidencia.
- El dinero que va al banco, vuelve o se cambia de moneda queda registrado sin parecer ingreso ni gasto.

## Lo que ya existe (no se rehace)

- `app.registrar_operacion` ya admite `caja_destino`, `importe_destino`, `tc` y `tc_real`, y el motor ya contabiliza traspasos y diferencia de cambio (`regla_linea.importe` `destino` y `diferencia_cambio`).
- El ahorro junto con la hoja ya genera su recibo AH en la caja de ahorro. El concepto se identifica por `uso = 'ahorro'`.
- `app.caja_movimiento` es la única fórmula de saldo. `caja_diaria`, el arqueo y los reportes salen de ahí.
- Patrones a reutilizar: idempotencia por clave y huella, aviso de duplicado, envío pendiente (`src/lib/envio-pendiente.ts`), anulación (`anular-recibos`, `anular-movimiento`) e impresión (`imprimirComo`).

## Decisiones

### Tipo de cambio

1. Tabla `app.tipo_cambio`: una tasa contable por organización y fecha, en Bs por dólar, con fuente (por defecto, BCB), evidencia (texto o enlace) y autor. Auditada.
2. `app.tc_del_dia(org, fecha)` es la única vía para obtenerla. Sin tasa de esa fecha, la operación se rechaza y el mensaje dice dónde registrarla. No se usa la de otro día en silencio: la pantalla propone la última, con su fecha, y la persona la confirma.
3. La tasa de una fecha se corrige solo si ninguna operación ni asiento la usó. Guardar la tasa y usarla se excluyen con un candado por organización y fecha.
4. La tasa real de un cambio va en `tc_real` y no reemplaza a la contable. Si se aleja más de 5 % de la contable, se pide confirmar.
5. Nada se recalcula después.

### Bancos

6. Una cuenta bancaria es una `app.caja` de tipo `banco`: hereda saldo, bloqueo, saldo no negativo y contabilización. Puede haber varias por moneda; las cuatro cajas de efectivo siguen siendo únicas por tipo y moneda.
7. Un banco **no se arquea** ni entra en los reportes de caja de ingresos o de ahorro como caja propia. En `/caja` va aparte, bajo «Bancos», y nunca se suma con el efectivo.
8. Los cobros siguen siendo solo en efectivo (CEO, 10-dic): ninguna función de cobro admite un banco.

### Traspasos

9. Función propia, `registrar_traspaso`, con serie propia y su concepto. Lleva origen, destino, importe, importe recibido si cambia la moneda, fecha, referencia (obligatoria si interviene un banco) y glosa.
10. Se permite: efectivo de ingresos ↔ banco, banco ↔ banco, y Bs ↔ USD. **La caja de ahorro no se traspasa**: es dinero de terceros en custodia y se guarda separado (CEO, 10-dic; la contadora confirma que los dólares en custodia no van al banco).
11. Un depósito queda firme al registrarlo; «efectivo en tránsito» no entra en esta entrega.
12. Se anula con la regla de siempre: CON el mismo día, ADM cualquier fecha.

### Ahorro sin hoja

13. `registrar_ahorro`: persona afiliada, vehículo opcional, importe y moneda. Usa la caja de ahorro de esa moneda y el concepto de uso `ahorro`. Mismos roles que un egreso; **AUX no** (DEC-03).
14. Aumenta caja y pasivo del afiliado. Nunca es ingreso ni genera interés.
15. La pantalla muestra lo ahorrado por esa persona, por moneda, sin sumar monedas. La devolución (AHO-03) va en un PR posterior, antes del 28-dic, y todavía no se ofrece.

## Pantallas

- `/ahorros`: registrar, recibo AH, los de hoy con reimprimir y anular.
- `/caja`: sección «Bancos» y acción «Traspaso».
- `/configuracion/cambio`: tasa del día, historial y corrección.
- `/configuracion/cajas`: alta de cuentas bancarias.
- Si falta la tasa del día, la pantalla que la necesita lo dice y enlaza a registrarla.

## Segundo paso, después de mergear obligaciones

Esa rama redefine `registrar_egreso`, `imprimir_recibos`, `filas_ingresos` y las funciones del asiento. **Esta rama no las toca.** Quedan para un PR chico posterior:

- egreso e ingreso en dólares y egreso desde banco;
- comprobante impreso del traspaso (COM-01).

Que obligaciones tome la tasa de `app.tc_del_dia` se hizo en esta rama, tras mergear obligaciones (decisiones 19–21).

## Supuestos, por confirmar con la contadora

| Supuesto | Si cambia |
|---|---|
| Una sola tasa contable por fecha, la oficial del BCB que ella elija (DEC-08) | Se agrega una segunda columna |
| La recepción del ahorro cierra el 30-nov: hoy no se bloquea después de esa fecha | Se agrega una fecha por gestión |
| «Caja chica» no es una quinta caja (DEC-28) | Se agrega un tipo de caja, con arqueo |
| **Por preguntar:** la diferencia de cambio de los traspasos va a **una sola cuenta**, para ganancia y pérdida (las deudas usan dos). ¿Le sirve o quiere dos? Aceptado así para esta entrega (decisión 16) | Se cambia el motor o la regla del traspaso |

## Verificación

- Depósito de 500: Debe 1110301, Haber 1110101; retiro de 200 al revés (`asientos_guia.csv`). El resultado no cambia y el dinero total tampoco.
- Cambio de USD 100 a Bs con la tasa real por encima y por debajo de la contable: la diferencia va a su cuenta y el asiento cuadra.
- Ahorro de 10 sin hoja: Debe 1110105, Haber pasivo del afiliado; no figura en ingresos.
- Dólares sin tasa del día: rechazo. Corregir una tasa usada: rechazo. Corregir y usar a la vez: una de las dos espera y nunca queda una operación con una tasa distinta de la tabla.
- Banco fuera del arqueo, de los totales de efectivo y de los cobros. Caja de ahorro fuera de los traspasos.
- Saldo negativo de banco: rechazo. Dos traspasos simultáneos por más del saldo: uno se rechaza. Traspasos cruzados A→B y B→A: sin interbloqueo.
- Repetir la clave con datos iguales y distintos; respuesta perdida en las dos pantallas.
- AUX y otra organización: sin acceso.

## Decisiones tomadas al implementar (21-dic-2026)

Estado: base de datos y cuatro pantallas hechas en la rama `feat/ahorro-cambio-bancos`. Migración `20270101100000_ahorro_cambio_bancos.sql`, pruebas `115_ahorro_cambio_bancos.test.sql` y `concurrencia_traspasos.sh`. Estas decisiones no estaban en el plan; la CTO o el CEO pueden revertirlas.

1. **La tasa de la tabla es obligatoria en las funciones nuevas, no en el motor.** `registrar_traspaso` y `registrar_ahorro` toman la tasa de `app.tc_del_dia` y rechazan sin ella (con la pista `sin_tasa`, que la pantalla traduce en un enlace). `app.registrar_operacion` sigue aceptando cualquier tasa si **no hay fila** en `tipo_cambio` ese día, porque las pruebas 95, 96, 97, 103 y 108 registran operaciones en USD con tasas arbitrarias. Si hay fila, el disparador `operacion_validar_tesoreria` rechaza una tasa distinta. Las obligaciones ya la exigen (decisión 19); egreso e ingreso en dólares quedan para el segundo paso.
2. **El concepto de traspaso se busca por `naturaleza = 'traspaso'`** (uno solo activo), no por un `uso` nuevo: así no se redefine `fijar_uso_concepto`. La lista de «Configuración» no tiene una fila para la tasa del día (las de traspasos y ahorro en dólares, en la decisión 21); `/configuracion` enlaza aparte a la tasa, a Cajas y a «Traspasos y ahorro en dólares».
3. **«Persona afiliada» = afiliación vigente o titularidad vigente de un vehículo.** La demo casi no tiene afiliaciones y el ahorro de la hoja ya va al titular. Confirmar con la contadora.
4. **`guardar_cuenta_bancaria` es una función nueva**; `guardar_caja` no admite el tipo `banco` (su comprobación de cuenta cambió: decisión 13).
5. **Un banco solo se mueve con traspasos** (disparador en el motor): cobros y egresos desde banco quedaban para un segundo paso. Hecho con BAN-06 (24-dic): egresos del banco general, comisiones, intereses y depósitos directos.
6. **La caja de ahorro no se traspasa**: lo rechaza `registrar_traspaso`; el motor sigue admitiéndolo porque las pruebas 95 y 103 hacen traspasos ING→AHO, y un disparador impide solo banco↔ahorro.
7. **`v_ahorros` lista solo los ahorros sin hoja** (`grupo_id` nulo): anular uno atado a una hoja anularía todo el cobro. La pantalla suma lo ahorrado por socio con `ahorro_de_persona` (incluye el de las hojas), por moneda.
8. **Recibo AH impreso: sin formato de 8 cm ni de dólares.** El recibo AH que existe es el formulario carta del sindicato (`Ahorro` en `recibos-impresos.tsx`), en Bs. No hay ticket de 8 cm en el repositorio. Se imprime ese formato para Bs; en USD la pantalla no ofrece imprimir, porque `imprimir_recibos` (que esta rama no puede redefinir) no entrega la moneda. **Propuesta, no hecha:** agregar un formato de ticket de 8 cm (`@page` de 80 mm, mismos campos) y la moneda en `imprimir_recibos` en el segundo paso.
9. **Candados:** la tasa usa un candado de aviso por organización y fecha: compartido para quien la lee (`tc_del_dia`, disparador) y exclusivo para `guardar_tipo_cambio`. Quien corrige no toma otro candado, así que no hay ciclo. Las cajas las bloquea el motor por id, de menor a mayor: los traspasos cruzados no se traban.
10. **La demo** agrega cuentas, cajas en USD, banco, tasas, tres traspasos y dos ahorros, dentro del mismo bloque `do` (`supabase db query` solo admite una sentencia).
11. **Sin aviso de duplicado en traspasos** (no estaba en el plan); la protección es la clave.

### Tras la revisión de Opus (21-dic-2026)

12. **Anular libera la tasa.** `tc_usada` y el control «ya hay operaciones con otra tasa» cuentan solo operaciones vivas (ni anulaciones ni anuladas) y asientos ni reversores ni revertidos. Una anulación que quedó **pendiente de asiento** sigue bloqueando la corrección, porque el asiento original sigue en el libro: se corrige después de contabilizar pendientes.
13. **Cuenta de una caja o banco:** tiene que estar en el plan vigente, ser de clase activo, imputable, activa, en su moneda y sin auxiliar. En `guardar_caja`, si la organización **todavía no tiene ningún plan vigente** no se comprueba (comportamiento de CTB-02b, probado en 95 y 97: las operaciones quedan pendientes); `guardar_cuenta_bancaria` sí la exige siempre.
14. **Con movimientos, el banco y el número de una cuenta no cambian** (el historial quedaría con otro nombre). El nombre sí. Un número mal tecleado que ya se usó no se corrige desde la pantalla.
15. **Una tasa que se aleja más de 5 %** de la última registrada antes (o, si no hay, de la más cercana) pide confirmación, también al corregir. `guardar_tipo_cambio` devuelve `requiere_confirmar` y no escribe.
16. **Una sola cuenta de diferencia de cambio**, para ganancia y pérdida: el motor (`generar_asiento`) admite un importe `diferencia_cambio` con signo sobre una cuenta (Debe si es positivo, Haber si es negativo). Dos cuentas separadas exigen cambiar el motor.
17. **Pantalla `/configuracion/traspasos`** (ADM y CON): crea el concepto `TRASP` (serie `TR`, que fija ADM en Series) con su regla, y la regla en USD del ahorro. La regla rige desde hoy; si hoy ya hay asientos con la cuenta anterior, se cambia desde mañana.
18. **Asiento pendiente:** un traspaso o un ahorro cuyo asiento no se pudo generar **se muestra como registrado** (el dinero se movió y la operación existe). Se ve en la lista de pendientes, agrupada por motivo, en Configuración → Plan de cuentas (vista `v_operaciones_pendientes`); se contabiliza con `contabilizar_pendientes`.

### Tras mergear obligaciones

19. **Las deudas en dólares usan la tasa del día** (`app.obl_tasa` → `app.tc_del_dia`). `tc` en la orden es opcional; si viene y no es la registrada, se rechaza. Sin tasa registrada no se crea ni se cobra o paga en dólares (con `fecha` pasada en una deuda sin efectivo, la de esa fecha). Cobrar en bolivianos sigue usando `tc_real`, que escribe la persona, y no exige tasa registrada. El candado de la tasa se toma después de los de caja y deuda.
20. **Qué tasas cuentan como usadas** (`app.tasas_vivas`): el `tc` de las operaciones vivas y el de las líneas de asientos vivos **sin operación**, salvo las que llevan la tasa en libros (`round(bs / importe_me, 6)`): rendición y condonación (movimiento `aplicacion`) y arrastres de saldo (`cierre`, `traspaso_plan`). Las líneas de un asiento con operación no cuentan: la de la deuda lleva la tasa en libros.
21. **`estado_configuracion`** parte de la versión de obligaciones: la fila `cajas` no cuenta bancos (tampoco en sus avisos) y hay dos filas nuevas que no frenan el cobro, `traspasos` (si hay un banco o una caja de ingresos en USD) y `ahorro_usd` (si hay caja de ahorro en USD), con aviso y ruta `/configuracion/traspasos`.

Pendiente / no hecho: comprobante impreso del traspaso (COM-01), egreso desde banco, ingreso y egreso en USD, devolución de ahorro (AHO-03), «efectivo en tránsito».
