# Plan: requisitos y entrega del Canastón (CAN-01)

| | |
|---|---|
| Fecha | 23-dic-2026 |
| Origen | Contadora, 22-dic (SIS-156, SIS-131; [`fuentes/respuestas-contadora-2026-12-22-tarde.md`](fuentes/respuestas-contadora-2026-12-22-tarde.md)) |
| Rama | `feat/canaston`, migración `20270119100000_canaston.sql`, prueba `139_canaston` |
| Límite | 28-dic |

## Regla

1. Solo hoja de ruta y radiomóvil reciben Canastón. Camioneta y volqueta: «no corresponde».
2. Para entregarlo, el vehículo tiene el mínimo de semanas de esa gestión (como hoy) y **quien es titular al entregar** tiene: cuota sindical y Pro-Canastón de esa gestión pagados, y ninguna multa pendiente.
3. Cuota, Pro-Canastón y multas se miran **por socio**: con dos vehículos se pagan una vez.
4. La cuota sindical la deben todos los socios, reciban o no el Canastón: hace falta la lista de quién no la pagó.
5. Una multa cuenta solo si está registrada como deuda y tiene saldo.
6. Una entrega por vehículo y gestión. Se otorga al vehículo aunque cambie de dueño.
7. La pantalla dice qué falta, no solo «no elegible».
8. No hay bloqueo por fecha.

## Decisiones técnicas

1. **Columna `app.concepto.requisito`**: nula, `cuota_sindical`, `pro_canaston` o `multa`. Es aparte de `uso`, porque un concepto con uso no se cobra en Otros ingresos. Varios conceptos pueden tener el mismo (hay dos de Pro-Canastón y tres de multa). La fija Contabilidad con `public.fijar_requisito_concepto`.
2. **La gestión pagada se guarda en la línea** (`operacion_linea.gestion`, que ya existe). `registrar_ingreso` acepta `gestion` solo en cuota y Pro-Canastón: obligatoria, exige socio, cantidad 1, y se rechaza si ese socio ya la pagó. Propuesta en pantalla: la gestión operativa en curso; se puede elegir la anterior o la siguiente.
3. **Lo pagado antes del sistema** se marca, no se cobra: `app.requisito_previo` (socio, gestión, requisito, motivo), solo ADM y CON, de a varios socios. No crea dinero ni asiento. Lo cobrado en 2026 no está en el sistema: sin esto nadie recibiría el Canastón de 2026.
4. **Multa pendiente:** deuda por cobrar del socio, con saldo, cuyo asiento de origen abona una cuenta de un concepto con requisito `multa`.
5. **Entrega:** `app.canaston_entrega` (vehículo, gestión, titular, fecha, quién la registró, observación). No se edita: se anula con motivo y se puede volver a entregar. Índice único parcial por vehículo y gestión sin anular. La base vuelve a calcular los requisitos con el vehículo bloqueado; la pantalla no decide.
6. No mueve inventario ni contabilidad: el gasto del Canastón se registra al comprarlo.
7. Entregan y anulan ADM y CON. Miran además VEN y FIS. AUX cobra la cuota y el Pro-Canastón, y no entrega.

## Fuera de alcance

- Medio Canastón y segunda herramienta (SIS-113), avisos de fechas límite (SIS-152).
- Recibo único con varios conceptos (SIS-143, SIS-163).

## Verificación

- pgTAP: cada requisito por separado y juntos; socio con dos vehículos; cambio de titular antes y después de entregar; doble pago de la cuota, también en dos cajas a la vez; pago anulado; pago marcado como previo; multa con saldo, pagada y anulada; entrega duplicada, anulada y repetida; los seis roles.
- Pantalla a 1366 y 390 px.

## Cómo quedó (23-dic)

Las reglas y las decisiones de arriba se cumplen tal cual. Lo que no estaba dicho y se resolvió al construir:

- **Requisito del concepto:** lo fijan ADM y CON, en la ficha del concepto o con el cargador (columna `requisito` de `conceptos.csv`). Solo en conceptos de ingreso sin `uso`. Una cuota o un Pro-Canastón con cobros vigentes ya no cambia de requisito.
- **Cobro:** `registrar_ingreso` acepta la gestión anterior, la actual o la siguiente. El candado es por socio, requisito y gestión, después de la caja y antes de la serie. La clave repetida compara también la gestión.
- **Kardex:** la vista Canastón suma «Qué falta» y «Entrega». La lista de quién no pagó es la vista «Falta pagar», con el marcado de «Pagado antes del sistema». Esa vista no tiene Excel.
- **Cuota, Pro-Canastón y multas se miran a hoy**, aunque la fecha de corte sea anterior. «Entregar» solo aparece con el corte en hoy.
- **Demostración:** `demo.sql` carga los tres conceptos, pagos, una marca previa y una multa, todo ficticio.

Límites conocidos:

- **Multas:** 10014, 10035 y 10051 están «por validar» en `conceptos.csv` (sin importe), así que el cargador no las crea. Mientras no se carguen, ninguna deuda cuenta como multa.
- **Multas cargadas como saldo de apertura** no cuentan: su asiento abona la cuenta puente y no la del concepto.

## Correcciones de la revisión (23-dic)

- La cuota y el Pro-Canastón no se registran como deuda: se rechaza una deuda por cobrar cuya contrapartida sea su cuenta. **Una deuda cargada como saldo de apertura sí puede representarlos** (abona la cuenta puente): al cobrarla en Cuentas no cuenta como pagada.
- «Pagado antes del sistema» solo en una gestión que ya había empezado cuando la organización se creó en el sistema.
- Sin conceptos de multa con regla vigente no se entrega.
- **Las cuentas de las multas tienen que ser exclusivas de multas:** toda deuda contra esa cuenta cuenta como multa. Si se corrige la cuenta de una regla ya usada, las deudas anotadas contra la anterior dejan de contar.
- **Cambio de modalidad dentro de la gestión:** si hay semanas pagadas con otra modalidad, queda «por revisar» y no se entrega. Contabilidad la marca exenta (antes hay que anular las nivelaciones). Las semanas del sistema anterior no guardan modalidad: ahí no se detecta.
- Un vehículo exento recibe el Canastón si el titular está al día.
- La cuota de una gestión pasada se cobra al precio de hoy.
- Del 28 al 31 de diciembre el Kardex abre en la gestión que termina; la ventanilla propone la siguiente y avisa si la anterior está sin pagar. Ese aviso no sale por una gestión que terminó antes de usar el sistema.
