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
