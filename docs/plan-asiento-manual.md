# Plan: asiento manual desde la pantalla (CTB-04)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | El CEO preguntó el 21-dic cómo se hacen los asientos diarios y no encontró dónde |
| Estado | Construido, corregido tras la revisión adversarial (21-dic) e integrado con el cierre del día (22-dic). Sin desplegar |
| Rama | `feat/asiento-manual` |

## Qué falta

El libro diario se consulta en Contabilidad y se llena solo con cada cobro, pago, ahorro y traspaso. No hay pantalla para escribir un asiento a mano. La base ya sabe validarlo y numerarlo (`app.crear_asiento`), pero la función es interna. Hace falta para depreciación, provisiones, ajustes, reclasificaciones y anticipos que pasan a ingreso (casos de `asientos_guia.csv`).

## Cómo quedó

Migración `20270107100000_asiento_manual.sql`. Pantallas `/contabilidad/asientos` y `/contabilidad/cierre`.

**Asiento manual**

1. CON y ADM registran y consultan (CEO, 21-dic). Anular: CON solo lo fechado hoy; ADM cualquiera. **Cambiado el 22-dic:** CON anula cualquier fecha ([`plan-roles.md`](plan-roles.md)).
2. Fecha, glosa, respaldo y dos o más líneas: cuenta, debe o haber, fondo si es ingreso o gasto, persona si la cuenta la exige. No se guarda si no cuadra.
3. Entran todas las cuentas imputables y activas del plan (CTO, 28-dic; antes no entraban las de caja, banco, «Disponibilidades», deudas, inventario ni ahorro). En esas el asiento es **extraordinario**: ver la última sección.
4. En una cuenta en dólares el tipo de cambio es el registrado para la fecha del asiento. La pantalla lo muestra y no se escribe; sin tasa de ese día se rechaza y enlaza a Configuración.
5. Solo en un mes abierto y sin fecha futura. El precierre y el cierre del día no lo frenan: el asiento manual no mueve el efectivo que se cuenta, así que entra en un día en precierre o ya cerrado mientras su mes siga abierto (a propósito, fijado por prueba). También contra las cuentas del ajuste de arqueo (6410101, 4310103): no altera el cierre.
6. No se edita ni se borra: se anula con un asiento inverso y motivo. Queda en la bitácora.
7. Clave de reintento. Si la sesión vence al registrar, lo escrito se conserva y se recupera al volver a entrar con la misma cuenta (también en Cuentas).

La diferencia de cambio al cierre (cajas, ahorro y deudas en dólares) no se hace a mano: la calcula «Ajuste por tipo de cambio» ([`plan-ajuste-cambio.md`](plan-ajuste-cambio.md)).

**Límite conocido: deudas y ahorro antes de configurarse.** El plan modelo no tiene un dato que distinga sus cuentas (el rubro «Derechos de cobro», «Préstamos por pagar» o «Ahorros, garantías y fondos de terceros» también cubre cuentas que sí llevan asiento manual). Hasta que se marcan como de deuda o se escribe la regla del ahorro, se ofrecen sin el aviso. Si reciben un asiento manual: para el ahorro basta anularlo; una cuenta de deuda ya no se puede marcar, ni anulándolo. **Marcar las cuentas de deuda y configurar el ahorro antes de usar esta pantalla.**

**Cierre de mes**

Cada mes pasa de abierto a en revisión y a cerrado; uno cerrado se reabre con motivo (ADM, y desde el 22-dic también CON). Un mes que todavía no empezó no se pasa a revisión ni se cierra, y tampoco el mes de un día en precierre ni el de su pase a banco (cerrar el día 31 pasa el efectivo con fecha del 1): primero se cierra o se reabre ese día. Lo impide la base. Al cerrar un mes con meses anteriores abiertos, la confirmación lo dice y deja seguir.

**Convivencia con el cierre del día:** registrar toma primero, compartido, el candado `cierre:<org>` y después el del plan, el mismo orden que `precierre_dia` y `cerrar_dia`. La guardia del mes no toma ese candado: el mes ya está bloqueado y se cruzaría con `precierre_dia`; el bloqueo de la fila basta. `concurrencia_asientos.sh` (g) y (h) lo prueban con las funciones reales.

**Límite:** la guardia mira el precierre confirmado. Si alguien pasa a revisión el mes del pase justo mientras se hace un precierre del último día del mes anterior, pasan los dos y `cerrar_dia` pide reabrir el mes.

## Avisos para la contadora

- **Anular no cambia el mes del asiento original.** El asiento inverso lleva la fecha del día en que se anula: si en enero se anula un asiento de diciembre, diciembre queda igual y la corrección aparece en enero. Lo que deba corregirse dentro de diciembre se hace antes de cerrarlo, con un asiento nuevo fechado en diciembre.

## Apertura y cierre del diario

El CEO confirmó el 21-dic que el día se cierra: precierre, arqueo, ajuste de la diferencia y cierre definitivo. Está en [`plan-cierre-a-banco.md`](plan-cierre-a-banco.md). No hay apertura: el día siguiente empieza solo.

**Cierre de mes:** entró en esta misma entrega (arriba): la contadora lo necesita para cerrar diciembre.

## Asientos extraordinarios (CTO, 28-dic-2026)

**Pedido.** El asiento manual deja usar todas las cuentas activadas del plan. Las que antes no salían (caja, banco, por cobrar, por pagar, garantías, inventario y ahorro) muestran al elegirlas un ícono rojo y «Solo usar esta cuenta en casos extraordinarios; su uso correcto no es en este apartado», con el enlace al lugar correcto. El CTO aprobó el pedido y las dos soluciones de abajo el 28-dic. Reemplaza la regla 3 de este plan para el asiento manual; el resto de los bloqueos (reglas de conceptos, contrapartidas, activos, traspasos entre fondos, arqueo) no cambia.

**Qué no hace.** El asiento mueve el libro y nunca el detalle: no cambia lo que espera el arqueo, ni la deuda de una persona, ni las existencias, ni el ahorro de un socio.

**Soluciones aprobadas**
1. Conciliación: la diferencia que viene de un asiento extraordinario se muestra como «asiento extraordinario», con su glosa y respaldo, y no frena el cierre anual. Las demás diferencias lo siguen frenando.
2. Inventario: la comprobación entre el libro y los materiales admite solo la diferencia de estos asientos.

**Sin cambios.** Respaldo obligatorio, roles CON y ADM, mes abierto, tasa registrada en dólares y anulación con motivo.

**Verificación.** Una prueba por grupo de cuentas (caja, banco, deuda, inventario, ahorro): el asiento se guarda, el detalle no se mueve, la conciliación lo explica, el cierre anual no lo cuenta y un descuadre de otro origen sí lo frena; al anularlo no queda diferencia. Después, vender y comprar materiales, cerrar el día y emitir los estados siguen funcionando.

### Lo construido

Migración `20270210400000_asiento_extraordinario.sql`, pruebas `223_asiento_extraordinario.test.sql` y `225_extraordinario_cuentas_y_plan.test.sql`.

- **Extraordinario** = asiento manual (o su anulación) con alguna línea en una cuenta reservada (`app.asiento_extraordinario`). No se guarda una marca: se deduce de las cuentas.
- **Protecciones relajadas, solo para el asiento manual y sus anulaciones:** la línea de caja o banco sin operación; la línea de una cuenta de deudas sin deuda (también en el traspaso de plan de esos saldos); el cuadre del inventario descuenta exactamente esas líneas. La persona sigue siendo obligatoria si la cuenta la exige.
- **Con un asiento a mano dentro, la cuenta no sale del control de saldos** (anulado también cuenta): una caja o banco no cambia de cuenta, una cuenta de deudas no se desmarca, un concepto de ahorro no cambia de naturaleza (salvo que otro concepto de ahorro use la misma cuenta) ni pierde su regla al guardar otra cuenta con la misma fecha (la versión queda reemplazada), y un banco no cambia de número (su nombre sí). La cuenta de un artículo no se cambia en ningún caso.
- **Lo que no frena:** dar de alta una caja o un banco en una cuenta de «Disponibilidades» que todavía no lo tenía (`app.cuenta_ocupada`), guardar otra versión de la regla del ahorro, devolver el ahorro de un socio (también después de un traspaso de plan) ni el ajuste por tipo de cambio (una cuenta de deudas sin deuda queda fuera).
- **Cuentas de «Disponibilidades» sin caja ni banco** (incluida 1110501, en tránsito): el aviso dice que falta el alta y enlaza a Configuración, Cajas. **El control de saldos no las mira** (solo las cuentas con caja o banco), tampoco el arqueo, y **el flujo de efectivo no las cuenta como efectivo hasta el alta**.
- **Conciliación:** causa «Asiento extraordinario» con glosa y respaldo; la cuenta que difiere solo por eso no cuenta como «no coincide» ni frena el cierre anual. El resumen del día dice de dónde viene la diferencia.
- **Siguen sin aceptar esas cuentas:** el traspaso entre fondos, las reglas de conceptos, contrapartidas, activos, planilla, apertura y cierre.
- **Límite:** en una cuenta de deudas o de ahorro que todavía no se marcó, el asiento no lleva aviso y la cuenta ya no se puede marcar (igual que antes).
- **Límite:** después de un traspaso de plan, las líneas del traspaso sí ocupan la cuenta: una de «Disponibilidades» sin alta que arrastra saldo escrito a mano ya no se puede asignar a una caja ni a un banco.
- **Límite:** la devolución de ahorro decide si un asiento a mano ya pasó al plan nuevo por el número de asiento, que ordena dentro del año. Si el asiento y el traspaso son de años distintos decide la hora de registro, que es la del inicio de la transacción: un asiento a mano del año anterior que se esté guardando justo mientras corre el traspaso podría contarse al revés.
