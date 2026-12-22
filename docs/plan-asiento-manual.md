# Plan: asiento manual desde la pantalla (CTB-04)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | El CEO preguntó el 21-dic cómo se hacen los asientos diarios y no encontró dónde |
| Estado | Construido y corregido tras la revisión adversarial (21-dic). Sin desplegar; se integra después del cierre del día |
| Rama | `feat/asiento-manual` |

## Qué falta

El libro diario se consulta en Contabilidad y se llena solo con cada cobro, pago, ahorro y traspaso. No hay pantalla para escribir un asiento a mano. La base ya sabe validarlo y numerarlo (`app.crear_asiento`), pero la función es interna. Hace falta para depreciación, provisiones, ajustes, reclasificaciones y anticipos que pasan a ingreso (casos de `asientos_guia.csv`).

## Cómo quedó

Migración `20270107100000_asiento_manual.sql`. Pantallas `/contabilidad/asientos` y `/contabilidad/cierre`.

**Asiento manual**

1. CON y ADM registran y consultan (CEO, 21-dic). Anular: CON solo lo fechado hoy; ADM cualquiera.
2. Fecha, glosa, respaldo y dos o más líneas: cuenta, debe o haber, fondo si es ingreso o gasto, persona si la cuenta la exige. No se guarda si no cuadra.
3. No entra ninguna cuenta de caja ni de banco, sin excepción, tampoco en dólares (el dinero se mueve con recibo o traspaso, para que caja y mayor coincidan). Cuenta como de caja o banco la configurada y también toda la del rubro «Disponibilidades», aunque todavía no se haya dado de alta, incluida 1110501 (efectivo en tránsito), sin excepción. Tampoco entran las de deudas (se mueven desde `/cuentas`) ni las de ahorro.
4. En una cuenta en dólares el tipo de cambio es el registrado para la fecha del asiento. La pantalla lo muestra y no se escribe; sin tasa de ese día se rechaza y enlaza a Configuración.
5. Solo en un mes abierto y sin fecha futura.
6. No se edita ni se borra: se anula con un asiento inverso y motivo. Queda en la bitácora.
7. Clave de reintento. Si la sesión vence al registrar, lo escrito se conserva y se recupera al volver a entrar con la misma cuenta (también en Cuentas).

La diferencia de cambio al cierre (cajas, ahorro y deudas en dólares) no se hace a mano: queda para FX-02.

**Límite conocido: deudas y ahorro antes de configurarse.** El plan modelo no tiene un dato que distinga sus cuentas (el rubro «Derechos de cobro», «Préstamos por pagar» o «Ahorros, garantías y fondos de terceros» también cubre cuentas que sí llevan asiento manual). Hasta que se marcan como de deuda o se escribe la regla del ahorro, se ofrecen. Si reciben un asiento manual: para el ahorro basta anularlo; una cuenta de deuda ya no se puede marcar, ni anulándolo. **Marcar las cuentas de deuda y configurar el ahorro antes de usar esta pantalla.**

**Cierre de mes**

Cada mes pasa de abierto a en revisión y a cerrado; solo ADM reabre uno cerrado, con motivo. Un mes que todavía no empezó no se pasa a revisión ni se cierra (lo impide la base). Al cerrar un mes con meses anteriores abiertos, la confirmación lo dice y deja seguir.

**Convivencia con el cierre del día:** registrar toma primero, compartido, el candado `cierre:<org>` y después el del plan, el mismo orden que `precierre_dia` y `cerrar_dia`. Al integrar faltan en `concurrencia_asientos.sh` los casos con las funciones reales (hoy se simulan con los mismos candados).

## Avisos para la contadora

- **Anular no cambia el mes del asiento original.** El asiento inverso lleva la fecha del día en que se anula: si en enero se anula un asiento de diciembre, diciembre queda igual y la corrección aparece en enero. Lo que deba corregirse dentro de diciembre se hace antes de cerrarlo, con un asiento nuevo fechado en diciembre.
- **Quien registra con fecha de ayer (o anterior) necesita a Administración para anularlo.** Contabilidad solo anula asientos fechados hoy.

## Apertura y cierre del diario

El CEO confirmó el 21-dic que el día se cierra: precierre, arqueo, ajuste de la diferencia y cierre definitivo. Está en [`plan-cierre-a-banco.md`](plan-cierre-a-banco.md). No hay apertura: el día siguiente empieza solo.

**Cierre de mes:** entró en esta misma entrega (arriba): la contadora lo necesita para cerrar diciembre.
