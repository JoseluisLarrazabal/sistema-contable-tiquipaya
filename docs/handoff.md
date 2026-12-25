# Handoff — Sistema Contable SMTT

Documento vivo. Se actualiza al cerrar cada iteración o PR.

## Reanudación (leer primero)

Actualizado el 24-dic-2026. Con este archivo, los planes que enlaza, Linear y git alcanza para seguir sin el chat anterior.

| | |
|---|---|
| Hito activo | Entrega de **todo el alcance (P1, P2 y P3) el 28-dic**: nada queda para enero (CTO, 21-dic). El CTO dio potestad técnica: consultarle solo lo que exija su intervención (cuentas, accesos) |
| Plan | [`plan-28-dic.md`](plan-28-dic.md): orden de trabajo, riesgo de ritmo y fechas de terceros |
| Avance | **242 de 326 puntos (74 %)** al 24-dic por la noche, contando los puntos de `backlog.md`, con el cierre de gestión, la boleta del depósito, la conciliación bancaria, los activos fijos, el cambio de plan de cuentas y el ajuste por tipo de cambio. No cuenta los pedidos posteriores al 21-dic, que no tienen puntos |
| Producción | Supabase `kdumwbowlnxkranahdtq`: **73** migraciones, hasta `20270203100000_traspasos_fondo`, la última aplicada. **Pendientes, a la espera del permiso del CTO:** `20270204100000` a `20270204500000`, `20270206100000`, `20270206200000`, `20270206300000`, `20270206400000`, `20270206500000` y `20270206600000`. Mientras falten, en producción no funcionan las pantallas nuevas ni el registro y la ficha de personas y vehículos. El 24-dic el CTO autorizó («te autorizo completamente todo») unir con las pruebas pasadas solo en local, porque GitHub Actions está detenido, y aplicar todas las pendientes. Se unió el PR #98 y se aplicaron 20, de `20270124100000_contingencia` a `20270203100000_traspasos_fondo`; antes y después, 0 operaciones y un usuario. Comprobado: todas las tablas con RLS, ninguna función abierta sin sesión, página de ingreso respondiendo, cero errores registrados. No verificado: las pantallas nuevas con un usuario real, porque la base sigue **sin configurar**. Para revertir la página: el despliegue anterior en Vercel; las migraciones no tienen vuelta atrás automática. Vercel despliega `main` |
| En curso | FX-02 y FX-03, y lo que sigue en la lista de abajo. Los dos programas de carga de producción, configuración ([`plan-carga-configuracion.md`](plan-carga-configuracion.md)) y socios, están en `main`; falta correrlos |

### Siguiente paso concreto

**Retomar aquí (24-dic).** Los ajustes del CEO y las respuestas de la contadora del 24-dic están construidos, revisados y publicados (PR #98), junto con el estado de cuenta en Excel (#89) y el informe a las bases (#91). El único plan es [`plan-28-dic.md`](plan-28-dic.md): cómo quedó cada historia y qué sigue. Contraste con lo que pidió el CEO: [`fuentes/respuestas-ceo-2026-12-23-informe.md`](fuentes/respuestas-ceo-2026-12-23-informe.md). Tareas SIS-206 a SIS-216.

- **Cierre de gestión (CTB-09, CTB-05, EF-33, EF-32, EF-10):** en `main` (PR #100, 24-dic); falta aplicar la migración en producción. Ajustes, revisión, aprobación, cierre, traslado del resultado y emisión: [`plan-cierre-gestion.md`](plan-cierre-gestion.md), «Cómo quedó». Migración `20270204100000`, prueba 170. Antes del primer cierre, elegir las tres cuentas en Configuración, «Cierre de gestión».
- **Socios y vehículos reales (24-dic):** el CTO entregó la lista oficial del sindicato y pidió cargarla en el sistema («si debe ser cargado al sistema»). Reemplaza la regla del 15-dic solo para esa lista; pruebas, demos y capacitación siguen con datos ficticios. Programa `pnpm cargar:socios` ([cómo correrlo](entrega/configuracion/README.md#socios-y-vehículos-cto)). Ensayado completo en una base local: 843 personas y 847 vehículos entran sin dudas; 283 de las 1.233 filas quedan para que la contadora las aclare. Incluye un corte a la mitad y la repetición. Revisado por un Opus: identidad de personas, privacidad y migración. Los vehículos entran con 2026 exento, porque la lista no trae las semanas pagadas (CTO, 24-dic). Migración `20270206100000` (dirección, año y notas), prueba 183. Falta correrlo en producción: antes, las migraciones pendientes y un usuario temporal de Contabilidad.
- **Conteo de inventario del cierre:** registrarlo a más tardar el 31-dic; el ajuste por conteo lleva la fecha del día.
- **Conciliación bancaria (BAN-03, BAN-04, BAN-05):** «Contabilidad», «Conciliación bancaria». Primero se carga el extracto; «Relacionar los que coinciden» junta lo que no deja dudas (número de boleta o de operación, o el mismo importe a siete días o menos si los números no se contradicen; nunca algo anulado) y el resto se marca a mano. Para cerrar se explica todo lo que no tiene pareja; solo un depósito de los últimos siete días se propone «en tránsito». Se cierra hasta un día ya terminado. No mueve dinero ni crea asientos: una comisión que falta en los libros se registra en «Movimientos del banco» y luego se relaciona. Con la conciliación cerrada, el extracto hasta esa fecha no cambia; si después entra a los libros algo con fecha anterior, la pantalla lo avisa. **La primera vez**, si la cuenta tiene saldo de apertura, hay que cargar a mano el saldo inicial del extracto como un movimiento y relacionarlo con la apertura. Migración `20270206200000`, prueba 184. Revisada con `/code-review high` y un Opus de contexto limpio: 14 fallos corregidos. **No verificado:** si el número de operación del extracto real es el de la boleta (si no lo es, esos pares se marcan a mano), Excel de Windows y lector de pantalla.
- **Activos fijos, depreciación y baja (ACT-02, ACT-03):** «Contabilidad», «Activos fijos», «Depreciación»: el sistema calcula por línea recta y Contabilidad registra. La venta se cobra con su recibo y luego se enlaza en la ficha del activo. Reporte a una fecha, comparado con los libros. Antes hay que elegir las cuentas y el fondo de cada categoría en Configuración. Reglas y pendientes: [`plan-activos.md`](plan-activos.md). Migración `20270206300000`, prueba 185.
- **Cambio de plan de cuentas (CTB-07):** Configuración, «Plan de cuentas», «Pasar los saldos al plan nuevo». Solo aparece cuando un plan reemplaza a otro. Las cuentas de cajas, deudas, ahorro, inventario y activos conservan su código entre versiones. Reglas: [`plan-cambio-plan.md`](plan-cambio-plan.md). Migración `20270206400000`, prueba 186.
- **Ajuste por tipo de cambio y custodia (FX-02, FX-03):** «Contabilidad», «Ajuste por tipo de cambio»: pone los saldos en dólares a la tasa de fin de mes o de año. La custodia es otra caja en dólares y moverlos no da ganancia ni pérdida. Antes hay que elegir las cuentas en Configuración, «Traspasos y ahorro en dólares». Reglas: [`plan-ajuste-cambio.md`](plan-ajuste-cambio.md). Migración `20270206500000`, prueba 187.
- **Cobrar en dólares en «Otros ingresos» y recibos en dólares (24-dic):** solo conceptos sin precio fijo; el recibo impreso ya dice la moneda y la tasa en todas las pantallas. Migración `20270206600000`, prueba 188. Detalle en [`plan-ajuste-cambio.md`](plan-ajuste-cambio.md).
- **Sigue:** planillas (PLA-02, PLA-03, PLA-04). Migración libre: `20270206700000`, prueba 189 (`20270205…` y 171 a 180 son de Anett). Reparto del 24-dic: [`linear.md`](linear.md).
- **Qué incluye:** libros con el formato del CEO (CTB-12, REP-08, REP-09), movimientos del banco (BAN-06, OPE-05), delegado que solo mira (ROL-06), fecha del pase (CAJ-02), garantías (OPE-06), ajustes controlados (CTB-13, INV-03), flujo de efectivo, patrimonio y notas (EF-03 a EF-05), número con año en los impresos, egresos sin elegir fondo, plan de pagos y nueva fecha del saldo (OPE-04, CXC-06, CXC-08), subcuentas (CTB-11), distribución por fondo (CFG-02), traspasos entre fondos (FON-01) y la trazabilidad (QA-01).
- **Traspasos entre fondos:** antes del primero, Contabilidad elige la cuenta del asiento en la misma pantalla. Va la misma en los dos lados (migración `20270204300000`); falta que la contadora diga cuál (SIS-166).
- **Boleta del depósito (CTB-08):** «Cajas y arqueo», «Movimientos del banco», «Depósitos del cierre del día». La contadora anota el número de la boleta de cada pase automático; primero salen los que no la tienen. Se puede corregir y la anterior queda en la bitácora. Si se cambia la fecha del pase, la boleta se conserva. Migración `20270204400000`, prueba 181.
- **Ahorro fuera de plazo y avisos (AHO-05, AHO-04):** desde la gestión 2027, el ahorro se recibe hasta el 30-nov y se reanuda en la semana 1. En medio, la hoja se cobra sin ahorro y solo Contabilidad (o Administración) lo registra en «Ahorros», con un motivo que queda en los movimientos del socio y la bitácora, no en el asiento ni en el recibo. En «Cobrar», la contadora y la auxiliar ven los avisos de plazo desde 15 días antes (ahorro) y 30 (Canastón) hasta el último día, no solo a los 15, 7 y 1: un aviso de un solo día se pierde si cae en domingo. Al elegir un vehículo, lo pagado, lo que falta y el mínimo. Con el talonario cuenta la fecha del papel. Migración `20270204500000`, prueba 182.
- **Recibos en rollo de 80 mm (COM-01):** «Ajustar impresión», en Cobrar, Ahorros, Otros ingresos y Vender material: cada puesto elige hoja carta o rollo; se guarda en el navegador. En rollo salen los recibos de cobro, ahorro, materiales y otros ingresos, sin firmas y con el alto de cada recibo. La hoja de ruta, los egresos y los arqueos siguen en carta. Sin probar con una impresora térmica: falta la marca y el modelo.
- **Clasificación del flujo de efectivo:** la confirma quien firme por QUIVO ([`plan-estados-financieros.md`](plan-estados-financieros.md)).
- **Informe contable (DOC-01):** corregidos el [documento compartido](https://claude.ai/artifact/PGooi9nkRCMJPaYMLAiGMA) y su copia, [`entrega/informe-logica-contable.md`](entrega/informe-logica-contable.md). Falta la guía de la contadora: se cambia junto con el sistema de práctica, para que muestre lo mismo.
- **Sistema de práctica:** hay que actualizarlo y reiniciarlo para ver estos cambios. No hacerlo con la contadora a mitad.
- **PR de Anett (código leído completo, 24-dic):** #60, #88, #90 y #93 a #97 no se unen: la función ya está en `main` de otra forma. #57 lo termina el equipo técnico (cinco puntos, en su comentario); #58 sirve el diseño, falta que el alto crezca y el modelo de impresora.
- **Vale lo último (CTO, 24-dic):** si dos respuestas se contradicen, manda la más reciente, sea de Anett o del CEO ([regla y casos](fuentes/respuestas-contadora-2026-12-24.md)). Con ella: máximo 10 cuotas por plan (migración `20270204200000`) y materiales a Bolsa Común en los datos de carga.
- **Pruebas de GitHub:** funcionan de nuevo. El CTO hizo público el repositorio el 24-dic y asume esa decisión. `main` estaba en rojo por un aviso del revisor de la base en `guardar_cuentas_traspaso_fondo`; se corrige en `20270204100000`.

1. **Configurar y cobrar.** Los saldos de apertura ([`plan-apertura.md`](plan-apertura.md)) ya están: Contabilidad, «Saldos de apertura», con archivo CSV, hasta 200 filas por carga. El ahorro que ya está en el banco no se carga hasta las seis cajas. Inventario y venta de materiales ([`plan-inventario.md`](plan-inventario.md)) ya están, con buscador de artículos en la venta: filtra por nombre y no oculta lo ya elegido.
   - **Configurar producción con un programa el 26 o 27-dic**, en lugar de a mano el 28 (aprobado por el CTO, 22-dic). Lo ejecuta el CTO cuando la contadora apruebe SIS-185; ella revisa el resultado.
   - Las reglas de hojas del 22-dic ([`plan-reglas-hojas.md`](plan-reglas-hojas.md)) ya están: mínimo por modalidad, volqueta anual, precio de cada gestión, feriados, ajuste de caja en un paso y dos firmas. **Antes de cobrar el 28-dic** hay que cargar el tarifario cerrado del 22-dic ([`respuestas-contadora-2026-12-22-tarde.md`](fuentes/respuestas-contadora-2026-12-22-tarde.md), SIS-185) con fecha 1-ene-2026 y los feriados. Las camionetas ya pagan el mes por adelantado, hasta el fin del mes siguiente y **sin pasar de año**: enero cobrado en diciembre espera a la contadora (SIS-175). Dos consultas abiertas en SIS-175: si las atrasadas compradas al final cuentan para la regla de 12 y qué debe un vehículo nuevo a mitad de año.
   - **Deuda de hojas** (SIS-178, [`plan-deuda-hojas.md`](plan-deuda-hojas.md)): hecha. Contabilidad registra en «Cuentas», «Deudas de hojas» lo que cada vehículo quedó debiendo de una gestión terminada (2026: desde el 28-dic y con fecha hasta el 31-dic), y en la ficha del vehículo autoriza a seguir comprando debiendo. **Antes de usarla en producción** `1120103` y `1120104` tienen que estar activas y marcadas como cuentas de deudas por cobrar.
   - **Recibo único** (SIS-163, [`plan-recibo-unico.md`](plan-recibo-unico.md)): hecho. Cada cobro imprime un solo recibo con todas sus líneas; la hoja de ruta va aparte, con otro botón, sobre su formulario. En Configuración, «Impresión», se apaga la hoja cuando QUIVO CONTROL la reemplace. Falta probarlo en la impresora real y sobre el formulario preimpreso.
   - **Contingencia** (CNT-01, SIS-46, [`plan-contingencia.md`](plan-contingencia.md)): hecha. En «Cajas y arqueo», «Contingencia», Contabilidad registra los recibos escritos en el talonario durante un corte: fecha original, número del papel y caja de quien cobró. El día no puede estar cerrado. Migración `20270124100000`. Falta que el sindicato imprima el talonario. Primero se registran los papeles y después se cuenta la caja. No verificado: lector de pantalla.
   - **Activos fijos** (ACT-01, SIS-91, de Anett): hecho. «Contabilidad», «Activos fijos»: alta, corrección, baja con motivo y número del asiento de compra; las categorías con su vida útil van en Configuración. La depreciación y la venta o baja con asiento van encima: [`plan-activos.md`](plan-activos.md). Migración `20270124200000`. Falta que la contadora confirme la vida útil de cada categoría.
   - **Devolución de ahorros** (AHO-03, SIS-68, [`plan-devolucion-ahorros.md`](plan-devolucion-ahorros.md)): hecha. «Ahorros», «Devolución de ahorros»: la contadora pone las fechas del comunicado y la secretaria devuelve el saldo completo dentro de ellas; la anticipada, con carta, solo la contadora. Migración `20270126100000`. Una cuenta de ahorro configurada antes de esa migración hay que volver a guardarla (en producción no hay ninguna).
   - **Extracto bancario** (BAN-02, SIS-75, de Anett, PR #84): hecho. «Contabilidad», «Extracto bancario»: la contadora carga lo que dice el banco desde un CSV o a mano, lo revisa antes de guardar y anula con motivo lo mal cargado. No mueve dinero ni hace asientos: es la base de la conciliación (BAN-03 a 05). Mismo número de operación, día, descripción e importe: ya estaba. Dos extractos que se pisan no repiten las comisiones sin número; a mano, uno igual se guarda con aviso. Avisa si un saldo no sale del anterior. Migración `20270127100000`. La evidencia es el nombre y la huella del archivo: el archivo no se guarda. No verificado: un CSV real de un banco boliviano (cada banco trae sus columnas y hoy hay que pasarlas a la plantilla), las plantillas CSV abiertas en Excel de Windows y miles de filas.
   - **Registro de errores** (DEV-03, SIS-43): hecho. «Configuración», «Errores del sistema», solo para el administrador: los 100 fallos técnicos más recientes del servidor y del navegador, uno repetido suma en su fila, con tope de 1.000 distintos. Se guarda el mensaje y la plantilla de la ruta, sin parámetros, usuario ni detalle de Postgres. `src/instrumentation.ts` escucha los `console.error` que ya existen: uno nuevo tiene que empezar con un nombre («caja: …») y una prueba lo comprueba. Si la base no responde solo queda en el registro de Vercel. No avisa por correo: hay que entrar a mirar. Migración `20270128100000`. No verificado: en Vercel (que la función no se congele antes de guardar).
   - **Estado de cuenta en Excel** (CXC-05, SIS-62): hecho, sin migración. En «Cuentas», con una persona elegida, «Estado de cuenta en Excel»: cada deuda con sus movimientos vigentes y el saldo después de cada uno. Sin persona descarga la lista. Lo demás de CXC-05 ya estaba: un cobro no puede superar el saldo, los cobros se anulan y la conciliación compara el auxiliar con el libro.
   - **Corregir recibos de otros días** (ROL-03, SIS-73): hecho. Se anula (asiento inverso con fecha de hoy), se registra el correcto como siempre y en «Cajas y arqueo», «Correcciones», se escribe el número del correcto. El vínculo está en `app.correccion`, aparte de la operación, que es inmutable; se puede cambiar o quitar y queda en la bitácora. Lo hacen Contabilidad y Administración; VEN y FIS lo ven. El correcto se escribe por su número («HR 000123»); si se repite de un año a otro, vale el más reciente. `operacion.corrige_a` queda sin uso. Migración `20270129100000`, prueba 156.
   - **Pruebas automáticas detenidas (23-dic, 21:37):** GitHub no arranca corridas nuevas: «recent account payments have failed or your spending limit needs to be increased». Se consumieron unos 2.000 minutos en diciembre, el cupo gratuito de un repositorio privado (estimado con la duración de las corridas). Lo resuelve el CTO en GitHub, «Billing & plans». Mientras tanto no se une nada sin su permiso; el del 24-dic cubre el PR de los ajustes del CEO.
   - **Informe a las bases** (CC-02, SIS-102, [`plan-informe-bases.md`](plan-informe-bases.md)): hecho. «Reportes», «Informe a las bases»: para cualquier periodo de hasta un año, saldo al empezar, ingresos, egresos, lo que no es ingreso ni gasto y saldo al terminar, con el resultado por fondo y dónde está el dinero. Resumen para presentar y detalle por documento para fiscalizar, con las mismas cifras; PDF con Imprimir y Excel con las dos hojas. Por lo cobrado y pagado, desde el libro, con comprobación contra el saldo de cajas y bancos. Lo ven ADM, CON, VEN y FIS. Migración `20270130100000`, prueba 157. Con 60.000 asientos simulados, el año en resumen tarda 0,7 s y en detalle unos 2,5 s. El resumen cabe en una hoja en la demo; con los 36 rubros del plan a la vez, los traspasos pasan a la segunda. No verificado: Excel de Windows e impresora real.
   - **Formularios que navegan al guardar** (PR #82): al registrar una segunda persona, vehículo, artículo, concepto o activo sin recargar, el formulario salía con los datos anteriores y el botón en «Guardando…». Corregido en `form-accion.tsx`.
   - Todo lo que mandó el CEO ese día: [`fuentes/aclaraciones-ceo-2026-12-22.md`](fuentes/aclaraciones-ceo-2026-12-22.md), con la boleta de pago, el finiquito y la impresora térmica al final.
2. Seis cajas (SIS-177): hechas. Deuda de hojas (SIS-178) y recibo único (SIS-163): unidos y en producción. Distribución por fondo (SIS-147): hecha. Sigue el PR #57 de Anett.
3. **Cierre anual y estados financieros** (bloques 5, 7 y 8 del plan): [`plan-cierre-gestion.md`](plan-cierre-gestion.md), SIS-168 y SIS-169. La contadora cierra y ve los preliminares; solo el superadministrador emite los revisados (CEO, 21-dic). El profesional externo del lineamiento V1.1 es QUIVO, el mismo superadministrador (CTO, 22-dic).

**Capacitación de la contadora (23-dic, pedida por el CTO).** Guía paso a paso en [`entrega/capacitacion/guia-contadora.html](entrega/capacitacion/guia-contadora.html): 31 pasos con capturas de la base ficticia. Es un solo archivo, se abre en cualquier navegador. El sistema de práctica se maneja con [`practica.sh`](entrega/capacitacion/practica.sh): `encender`, `reiniciar` (vuelve a los datos del principio, unos 20 segundos), `estado` y `apagar`. Corre en el equipo del CTO, en el worktree `capacitacion` (proyecto `smtt-practica`, puertos 5482x en un `supabase/config.jsonc` que **no se versiona**). Desde otra computadora de la red se entra por `https://<ip>:3443` con certificado propio, porque la sesión no se guarda por http fuera del mismo equipo. Al terminar la capacitación: `practica.sh apagar`, borrar los volúmenes `smtt-practica` y quitar el worktree. Las capturas envejecen: rehacerlas si cambia una pantalla. **Observación del CEO sobre el asiento manual (23-dic, 9:35, mirando producción):** «puede haber más de 2 cuentas en un asiento, hasta 10». Ya se admiten de 2 a 100 con «Agregar línea», pero la pantalla abre con dos bloques altos y no se nota; en producción además la lista sale vacía porque no hay plan de cuentas. Propuesta pendiente del visto bueno del CTO: mostrarlo en filas (cuenta, Debe, Haber).

**Informe contable para la contadora y el CEO (23-dic, pedido por el CTO).** Cómo nace cada asiento, los libros, los cierres y qué falta: [documento compartido](https://claude.ai/artifact/PGooi9nkRCMJPaYMLAiGMA), con copia en [`entrega/informe-logica-contable.md`](entrega/informe-logica-contable.md). Se actualiza cuando cambie una regla contable.

**Consulta de ahorros (SIS-67, de Anett, PR #64).** En Ahorros, para contadora y administrador: saldo por socio, sus movimientos y cobertura (dinero del ahorro contra lo que se debe). El banco de ahorros se reconoce por su uso, y la cobertura se trunca para que 99,996 % no se lea 100 %. En producción. No verificado: lector de pantalla y más de 200 movimientos.

**Correcciones de la contadora en la capacitación (23-dic).** Son 12 tareas y una de preguntas, SIS-190 a SIS-202, todas de Anett, más tres de sus apuntes de ese día (SIS-203 a SIS-205): [`fuentes/respuestas-contadora-2026-12-23.md`](fuentes/respuestas-contadora-2026-12-23.md), calendario en [`linear.md`](linear.md). Cinco esperan las respuestas de SIS-190. **CAT-04 (SIS-191) entra antes de la carga de producción.** Hasta aclararlo, el ahorro sigue en el libro como pasivo.

Respuestas de la contadora del 22-dic por la tarde y revisión de los PR de Anett: [`fuentes/respuestas-contadora-2026-12-22-tarde.md`](fuentes/respuestas-contadora-2026-12-22-tarde.md).

Decisiones del 21-dic: [`fuentes/aclaraciones-ceo-2026-12-21.md`](fuentes/aclaraciones-ceo-2026-12-21.md). Las semanas ya transcurridas se cobran con el concepto y la tarifa de nivelación: si no están configurados, no se cobran.

**Antes de usar el cierre del día en producción** ([`plan-cierre-a-banco.md`](plan-cierre-a-banco.md), «Cómo quedó»): fijar el banco de destino de cada caja, tener el concepto de traspaso y tener activas `6410101`, `4310103` y la cuenta de banco del ahorro (`1110303`): el plan modelo ya las trae activas. La contadora registra sola el ajuste de un faltante o sobrante, con motivo (CEO, 22-dic). El pase a banco salta sábado, domingo y feriados (contadora, 22-dic): el de un viernes lleva fecha del lunes. Lo cobrado un sábado o domingo entra en el cierre del lunes. Si la caja de ahorro pasa a banco, no hay cómo traer dinero para devoluciones hasta AHO-03.

**Roles** ([`plan-roles.md`](plan-roles.md), en `main` y producción): seis roles, con los usuarios reales por crear. La prueba 124 clasifica toda función pública: una nueva sin clasificar la hace fallar. La contadora anula cualquier fecha y reabre meses; delegado y fiscalizadores ven; al delegado Administración puede habilitarle vender hojas o registrar ahorro (apagado de fábrica).

**Antes de registrar asientos a mano:** marcar las cuentas de deudas y configurar el ahorro. Una cuenta con un asiento manual ya no se puede marcar como de deuda, ni anulándolo.

**Antes de la primera operación real:** activar el plan de cuentas y marcar las cuentas de deudas (en el modelo, `1120602`, préstamos a afiliados, entre otras). Una cuenta que ya tiene líneas en el libro no se puede marcar nunca.

### Carga de la configuración (SIS-184)

- **Hecho:** `pnpm cargar:configuracion [--aplicar]` con los datos en [`entrega/configuracion/`](entrega/configuracion/README.md): plan de cuentas, gestiones, fondos, series, cajas, feriados, conceptos con reglas y precios, traspaso, deudas y artículos. Se puede repetir. Se activó `1110303` en el plan modelo.
- **Falta, de terceros:** las filas «por validar» (la columna `falta` dice qué responder): precios sin definir, líneas, nombre y número de los dos bancos y los adhesivos y llantas. El 26 se decide qué precios entran como importe libre (columna `si_no_responde`; el programa no la aplica).
- **Falta, nuestro:** correrlo en producción el 26 o 27, con respaldo antes y con el Canastón y las cuentas del plan ya migrados. Después, crear los usuarios y **asignar a cada uno su caja** en Configuración, Cajas: sin eso nadie cobra. Las seis cajas ya van «listo», cada una con su cuenta. Probado el 23-dic en una base vacía con bancos ficticios: 239 pasos, y repetirlo no escribe nada. La reposición (10016) entra solo para Contabilidad: el CEO quiere que la cobre la auxiliar con importe variable y la base aún no lo admite (`concepto_aux_solo_venta`).
- **Revisado:** `/code-review high` y un Opus con contexto limpio el 23-dic; hallazgos aplicados. No verificado: corrida en producción, pantallas y archivos guardados desde Excel real. Los gastos de neumáticos o materiales para uso propio no tienen concepto.

### Después, en el orden del plan

| Bloque | Historias (issue) | Notas que no están en el issue |
|---|---|---|
| Caja y moneda, segundo paso | COM-01 (SIS-23, Anett) | PR chico: egreso en dólares, egreso desde banco. El ingreso y los recibos en dólares están hechos (24-dic). Falta el modelo de la impresora. REP-04 agrega la línea de egresos por banco. Detalle en [`plan-ahorro-cambio-bancos.md`](plan-ahorro-cambio-bancos.md), «Segundo paso» |
| Contabilidad | CTB-05 | Sumas al 31-dic necesita poder excluir el asiento de cierre |
| Operación | DEV-03 (SIS-43) y CNT-01 (SIS-46): hechos | |
| Pruebas y entrega | QA-01 (SIS-11), QA-03 (SIS-56), IMP-01 (SIS-57), CAP-01 (SIS-47) | Falta la prueba pgTAP que lea `asientos_guia.csv` (casos de Anett en SIS-140) y el pulido visual del arqueo |

### Sin verificar

- Seis cajas ([`plan-cajas-por-responsable.md`](plan-cajas-por-responsable.md)): impresión de la constancia en papel. **Antes de cargar producción:** el programa de carga todavía admite una sola caja por tipo y moneda.
- Conciliación ([`plan-conciliacion.md`](plan-conciliacion.md)): tiempo en la base alojada (0,75 a 0,94 s con 100.000 líneas en local). El ajuste por tipo de cambio ya no sale como diferencia (24-dic).
- Estados financieros preliminares ([`plan-estados-financieros.md`](plan-estados-financieros.md)): impresora real, lector de pantalla, tiempo en la base alojada y el estado «No cuadra». Falta exportar e imprimir en limpio (EF-10), los revisados y aprobados (EF-32).
- Adelanto de camionetas: el Excel del kardex con semanas futuras pagadas, el rechazo del cambio de modalidad visto en la pantalla (sí con pgTAP y concurrencia) y la impresión en papel. Límite aceptado: dar de baja una camioneta con semanas adelantadas no avisa; hay que anular antes ese recibo.
- Saldos de apertura: un archivo guardado desde Excel real, la descarga de la plantilla y una carga a la vez que una venta. Revisión: Opus con contexto limpio, `/code-review high`, seguridad y gate de UI; hallazgos aplicados.
- **Datos de práctica (DEMO-02, SIS-184):** una sola fuente, `supabase/demo.sql` con `pnpm db:demo`: seis roles, las cuatro modalidades y un vehículo que debe cuatro gestiones. Guía en [`entrega/demo/README.md`](entrega/demo/README.md). El cargador roto `cargar-demo.sh` y sus CSV se retiraron. **No habrá demostración el 25** (CTO, 23-dic): la capacitación se hace en el sistema de práctica. El sistema de práctica de la contadora toma la fiscalización y la camioneta cuando se actualice su worktree.

- Devolución de ahorros: impresión en papel, lector de pantalla y una campaña con cientos de socios.
- Cierre del día: la migración sobre una base que ya tenga conteos de arqueo (en producción no hay), impresión en papel y lector de pantalla.
- Nivelación de varias gestiones: impresión en papel, lector de pantalla y el cruce de la medianoche del domingo (una semana pasa de actual a atrasada: la pantalla manda cuántas atrasadas vio y el servidor rechaza si ya no coincide, aunque las dos tarifas sean iguales; probado con pgTAP y con la fecha simulada, no en la noche real).
- Numeración anual: los scripts de concurrencia no se corrieron con el reloj adelantado (la suite pgTAP sí, del 31-dic al 3-ene). El relleno de años de la migración no tiene prueba propia; en producción no hay documentos.
- Cuentas por cobrar y por pagar: sin probar: lector de pantalla, impresión en papel y el cruce de medianoche.
- En el navegador: las filas nuevas de `/configuracion` (deudas, traspasos, ahorro en dólares), el aviso de cuentas de deuda al activar un plan y el guardado correcto de la cuenta del ahorro en dólares.
- Impresión real en papel, y Excel de los libros en Vercel (el anual pesa 2,6 MB; el límite es 4,5).
- `/code-review high` y `/security-review` como comandos en los PR #47, #48 y #49. Cada uno pasó la revisión adversarial de un Opus con contexto limpio y se corrigió lo hallado; las correcciones posteriores las revisó el chairman, no otro Opus.
- Error menor conocido: en `supabase/demo.sql`, `DEMO-V6` está de baja con la placa sin cerrar y `reactivar_vehiculo` falla con él. Solo afecta a la demo.

- Asiento manual: lector de pantalla. Si se pasa a revisión el mes del pase justo mientras se hace el precierre del último día del mes anterior, pasan los dos y `cerrar_dia` pide reabrir el mes (por lectura, sin reproducir).

### Reglas entre ramas

- `supabase/config.jsonc` se modifica en cada worktree por la pila local: **nunca se commitea**.
- Si una rama se mergea antes que otra con migración de fecha anterior, `db push` rechaza la atrasada: al hacer el rebase se le cambia la fecha. `20270109…` es de inventario, `20270110…` de apertura y camionetas, `20270111…` de cajas y estados financieros, y `20270112…` a `20270118…` de Anett (ver [`linear.md`](linear.md)). `20270119…` es del Canastón; `20270120…` de cuentas del plan, `20270121…` de la deuda de hojas y `20270122…` de las correcciones del 23-dic (pruebas 143 a 149); la siguiente libre es `20270123…`, prueba 150. Cajas pasa a `20270111300000`. El Canastón va después de cajas. El cierre redefine `asiento_validar`, `operacion_validar`, `operacion_hija_validar` y `bloquear_plan_compartido`: partir de su versión al tocarlas.
- Una tabla auditada nueva necesita su `comment on table app.x is 'bitacora:{...}'`; sin él falla a propósito la prueba 118 (ejemplos en la migración de kardex).

### Esperando a otras personas

| Qué | Quién | Hasta | Si no llega |
|---|---|---|---|
| Ajustes de cierre que usa el sindicato (SIS-167) | Contadora, por Anett | 23-dic | El ajuste por inflación y el de UFV, apagados |
| **Dudas que quedan del 22-dic** (SIS-175): camioneta por semana o por mes, precios de años pasados, plazo de la volqueta, caja del delegado y de la secretaria, feriados, plan de pagos | Contadora, por Anett | 23-dic | Camioneta sin precio: no se le cobra. Una gestión sin precio cargado no se puede nivelar |
| El documento V3 del Libro Diario (SIS-215). Lo demás se respondió el 24-dic: [`fuentes/respuestas-contadora-2026-12-24.md`](fuentes/respuestas-contadora-2026-12-24.md) | Contadora, por Anett | 26-dic | Formato V2 del CEO |
| DEC-25, 28, 04 y 17 | Contadora, por Anett | 23-dic | Valores por defecto: la nivelación se reparte como la hoja; la frecuencia va completa a Administración; una caja compartida por moneda |
| Impresora de rollo de 8 cm (la de hojas es una Epson L3310) | Contadora, por Anett (SIS-175) | 23-dic | El rollo está hecho; falta probarlo con la impresora real |
| Hora y participantes de la prueba (26) y la capacitación (27) | CEO | 22-dic | |
| Hoja de ruta preimpresa en blanco (el plan V1.1 lo aprobó el CEO el 22-dic) | Contadora o CEO | 23-dic | Se usa el plan V1.1 |

Avisar a la contadora, si no se hizo: hay diferencias sin explicar en su Excel (Bs 10,52) y en la presentación (Bs 437.011,11).

### Respaldos (SEG-03, hecho)

- Procedimiento completo: [`respaldo.md`](respaldo.md). Corre a diario a las 03:17 desde el repo **privado** `sistema-contable-tiquipaya-respaldos`: guarda en GitHub y en Cloudflare R2, cifrado.
- **Probado el 20-dic:** respaldo real restaurado con la clave verdadera; «Enforce SSL» activo; corrida manual correcta de punta a punta, con copia en R2 (`respaldo-2026-12-20-2312`).
- **Corrida automática comprobada:** la del 21-dic empezó a las **12:53**, no a las 03:17 (GitHub atrasa las tareas programadas), y terminó bien, con copia en GitHub y en R2. Hay una copia por día, pero la hora no es fija.
- PR #1 de ese repo mergeado el 21-dic con aprobación del CTO. El CTO informó que ya configuró en R2 el borrado de `diario/` a los 90 días y el bloqueo de `mensual/`; no se comprobó desde aquí.
- `scripts/respaldar.sh` tiene una copia idéntica en ese repo: si se cambia una, se cambia la otra.
- **No borrar** `~/smtt-respaldos-clave-privada-age.txt` ni `docs/keys/`: el CTO los conserva a propósito. Nunca se versionan ni se imprimen.

### Comandos y trampas

- **Migrar producción**, desde la raíz de `main` y solo con el PR mergeado. Primero con `--dry-run`:
  ```bash
  set -a && . ./.env.produccion && set +a
  node_modules/.bin/supabase db push --db-url "$SUPABASE_DB_URL" --yes 2>&1 | sed -E 's#postgres(ql)?://[^ ]+#<url>#g'
  ```
  Nunca `seed.sql` ni `demo.sql` ahí. Nunca imprimir los valores de `.env.produccion`.
- **MCP de Supabase:** `supabase-smtt` es este proyecto y se usa solo para leer. El MCP `supabase` a secas es **otro proyecto real (taxi)**: nunca escribir ahí.
- **Cada worktree, su pila:** cambiar `project_id` y puertos en `supabase/config.jsonc` sin commitearlo, y arrancar con `-x studio,logflare,vector,imgproxy,storage-api,realtime,edge-runtime,mailpit,postgres-meta`. Al terminar, `supabase stop --project-id <nombre> --no-backup`. No tocar contenedores de otros proyectos.
- **Next 16.5** tiene cambios incompatibles: leer `node_modules/next/dist/docs/` antes de escribir. Con `cacheComponents`, las páginas visitadas siguen ocultas en el DOM.
- **Base de datos:** tablas en `app`; en `public`, solo vistas `security_invoker` y funciones con `search_path=''` y `app.exigir_rol`. Dos ramas no reescriben la misma función a la vez. Máximo tres ramas.
- **Reglas de ventanilla del CTO:** el saldo se muestra por caja y nunca suma ingresos con ahorro; Enter con el efectivo vacío no cobra; el ahorro arranca vacío.
- **Datos:** solo ficticios. `docs/ultimo enviado por el ceo/` y la carpeta de fuentes tienen nombres reales: no copiar nada de ahí al repo ni a Linear.
- **Si un cambio toca un PR o una tarea de Anett**, se comenta ahí para que le llegue el aviso.

## Estado actual

- **Qué funciona en `main`:** acceso y roles, configuración inicial, socios y vehículos, cobro de hojas con ahorro, nivelación y frecuencias, otros ingresos, egresos, anulación, caja diaria, arqueo, los cuatro reportes diarios, los libros contables (Diario, Mayor, Sumas y Saldos), ahorro sin hoja, tipo de cambio, bancos y traspasos, cuentas por cobrar y por pagar, kardex con semanas sin comprar y Canastón, consulta de la bitácora, cierre del día con pase a banco, asientos manuales, cierre de mes y la impresión de recibos.
- Desarrollo local: ver [`README.md`](../README.md). Supabase local usa puertos desplazados +200 (API 54521, DB 54522, Studio 54523). Datos de demostración: `pnpm db:demo` (se niega a correr fuera de la base local).
- El repo sigue **privado**. Hacerlo público es decisión del CTO.
- Fuentes del cliente en `Documentos sobre los cuales determinar el plan de implementacion del proyct/`: ignoradas por git (credenciales del sistema viejo y datos personales). No moverlas al repo.

## Documentos

| Documento | Contenido |
|---|---|
| [`evaluacion-contable.md`](evaluacion-contable.md) | Diagnóstico contable-financiero, hallazgos, recomendación de go-live |
| [`evaluacion-backlog.md`](evaluacion-backlog.md) | Pasante vs CEO v2.0 vs corrección senior; destino de cada historia |
| [`arquitectura.md`](arquitectura.md) | Stack, modelo de datos, motor contable, seguridad, migración, costos |
| [`backlog.md`](backlog.md) | Backlog final (fuente única para Linear), milestones, decisiones pendientes (§P4) |
| [`plan-implementacion.md`](plan-implementacion.md) | Plan aprobado por el CTO el 9-dic-2026 |
| [`plan-cuentas.md`](plan-cuentas.md) | Diagnóstico del plan actual y criterios (DEC-01) |
| [`plan-cuentas-modelo/`](plan-cuentas-modelo/README.md) | Plan de cuentas V1.1: propuesta V1.0 del CEO con correcciones, CSV importable, mapa de conceptos y preguntas |
| [`plan-motor-contable.md`](plan-motor-contable.md) | Diseño del libro y del motor de reglas (CTB-02) |
| [`linear.md`](linear.md) | Proyectos, documentos y mapa ID → issue de Linear |
| [`fuentes/respuestas-ceo-2026-12-10.md`](fuentes/respuestas-ceo-2026-12-10.md) | Respuestas definitivas del CEO (v2.0, 10-dic). Los PDF (respuestas, guía de consultas a la contadora, DEC-23 módulo EEFF) están en la carpeta de fuentes ignorada, subcarpeta `ceo-2026-12-10/` |
| [`fuentes/archivos-ceo-2026-12-20.md`](fuentes/archivos-ceo-2026-12-20.md) | Excel, presentación y fotos que envió el CEO el 20-dic: cruce con el backlog, lo que se agregó (CC-02, CXC-01, CXC-02, KAR-01), la decisión nueva DEC-28 y los valores por defecto. Los originales no se versionan |
| [`artifacts/decisiones-contadora.html`](artifacts/decisiones-contadora.html) | Formulario de 18 decisiones (todas las de §P4 salvo DEC-15, costos, que es del CEO). Publicado en https://claude.ai/artifact/2b4Khv6L7fLDdEgJzUe4KR (privado; el CTO lo comparte como Contributor). Respuestas en la db del artifact, colección `respuestas`, un documento por ID |
| [`respaldo.md`](respaldo.md) | Respaldo externo cifrado (SEG-03): qué se guarda, retención, restauración tras un desastre y simulacro mensual |

## Decisiones registradas

| Fecha | Decisión | Quién |
|---|---|---|
| 9-dic-2026 | Stack Next.js + Supabase | CTO |
| 9-dic-2026 | MVP al 28-dic = operativo + contable núcleo; resto enero–febrero | CTO |
| 9-dic-2026 | Revisión del CEO v2.0 como base del backlog; backlog de la pasante sustituido | Dirección técnica |
| 9-dic-2026 | Go-live en dos cortes: operativo 28-dic, contable 1-ene-2027 (saldos provisionales + ajuste); corrida en paralelo con asiento resumen diario; regla de corte 20-dic | Propuesta tras crítica adversarial, pendiente de validar con CEO |
| 9-dic-2026 | Se mantiene CXP-02 en el MVP pese a la crítica (sin pagos, la CxP no sirve desde el 1-ene) | Dirección técnica |
| 9-dic-2026 | Merge del PR #1 sin CI, con OK explícito del CTO | CTO |
| 9-dic-2026 | Las decisiones de negocio viven en `backlog.md` §P4 (no en un archivo aparte, para no duplicar) | Dirección técnica |
| 10-dic-2026 | Respuestas P4: kardex por vehículo; 48 hojas solo condicionan el Canastón (sin bloqueo de gestión); fondos como dimensión analítica; solo efectivo; 3 roles; un plan oficial; QUIVO propone el plan nuevo; retenciones manuales; promedio ponderado móvil (propuesta) | CEO |
| 10-dic-2026 | Ventanilla contabiliza sobre plan v0 (actual de Contabilidad Visual); apertura 2027 con saldos conciliados; v1 al 1-ene si se aprueba antes del 20-dic, si no traspaso v0→v1 (CTB-07) | Propuesta dirección técnica, **pendiente OK del CTO** |
| 10-dic-2026 | La propuesta del plan de cuentas v1 pasa de Anett al CTO | CTO |
| 10-dic-2026 | El repo será **público** y sin GitHub Pro. Se le advirtió que `docs/` y el historial contienen finanzas del cliente, situación tributaria, condiciones comerciales y nombres. Lo gestiona el CTO | CTO |
| 10-dic-2026 | Regla global 4: merge sin confirmación si CI verde y gates de revisión pasados, aunque no haya branch protection | CTO |
| 10-dic-2026 | Merge del PR #3 con OK explícito del CTO; instrucción de continuar el proyecto | CTO |
| 10-dic-2026 | ROL-01 sin tabla de permisos por acción: control grueso con `exigir_rol` en cada RPC y tope de conceptos AUX en CAT-01 (una sola fuente de verdad) | Dirección técnica, tras review Opus |
| 10-dic-2026 | Periodos contables = meses calendario (DEC-05); gestiones contiguas; serie usada no cambia su correlativo | Dirección técnica, tras review Opus |
| 10-dic-2026 | Los datos reales del cliente (plan de cuentas, saldos, socios, vehículos, kardex, stock, correlativos) no se cargan durante el desarrollo: el cliente los entrega al final. Se desarrolla y prueba con datos ficticios. Consecuencia: el plan v1 no llega al 20-dic y 2027 arranca en v0, salvo que los datos lleguen antes | CTO |
| 10-dic-2026 | Vercel gratis y Supabase gratis por el momento; se descartan los planes Pro. El CTO fue advertido de que Vercel Hobby no admite uso comercial (`arquitectura.md` §8) | CTO |
| 10-dic-2026 | La contadora no acepta arrancar el 28-dic en paralelo con el cierre, ni puede exportar catálogo o saldos de ahorro. Se mantiene el 28-dic como corte directo, sin paralelo; descartado el 1-feb-2027 propuesto por dirección técnica | CTO |
| 10-dic-2026 | Entrega 0 km: el sistema se entrega listo para usar y vacío; se prueba con datos ficticios; la migración es posterior | CTO |
| 10-dic-2026 | Sistema nuevo, sin migración: no se cargan cuentas ni saldos del sistema actual ni se espera el `.bak`; se descartan MIG-*, la historia 2022–2026 y el traspaso v0→v1. El plan de cuentas es diseño propio (plan modelo importable). Los formatos de impresión de la contadora (HR, ahorro, venta de materiales) se mantienen | CTO |
| 10-dic-2026 | Contabilidad Visual es solo referencia: se toma lo que el negocio necesita (conceptos, series, formatos, reportes), no su diseño ni sus defectos. El objetivo es un sistema mejor | CTO |
| 14-dic-2026 | Anett aceptó la invitación a Linear; se le asignan 9 issues (`linear.md`) | CTO |
| 14-dic-2026 | El libro exige aislamiento READ COMMITTED y `tc` ≤ 1000. El dueño de la base puede saltarse los triggers (`session_replication_role`, `DISABLE TRIGGER`): no se puede impedir desde la base, queda para SEG-02 | Dirección técnica, tras review Opus |
| 14-dic-2026 | CTB-02b: el asiento debe mover cada caja exactamente como la operación; la regla de moneda específica gana siempre (revisable con la contadora); una operación sin asiento solo se anula en su mismo mes. Detalle en `plan-motor-contable.md` | Dirección técnica, tras review Opus |
| 14-dic-2026 | Pantallas: el CTO eligió la propuesta visual A («libro de caja») sobre la B («talonario»), con tres correcciones: saldo separado por caja (no sumar ingresos y ahorro), Enter con el efectivo vacío no cobra, ahorro vacío por defecto (voluntario). Copia en `artifacts/ventanilla-a.html` | CTO |
| 15-dic-2026 | UI-01: sesión solo en cookies httpOnly del servidor (sin cliente de Supabase en el navegador); sin sesión, el proxy redirige a `/entrar`; token rechazado (4xx) = anónimo, caída (red, 5xx) = página de error con «Salir y entrar de nuevo»; plazo de 8 s por llamada a Auth. Pendientes antes de producción en `arquitectura.md` §5 | Dirección técnica, tras review Opus |
| 14-dic-2026 | Una hoja = una operación = un número HR (el reporte real del 3-nov muestra 124 hojas, cada una con su número, y la hoja impresa tiene un solo campo semana). Pagar 4 semanas = 4 recibos HR y a lo sumo un AH, unidos por `grupo_id`. Semanas ISO; gestión = año ISO (verificado con un recibo real: 3-nov-2026 = semana 45) | Dirección técnica |
| 15-dic-2026 | CAT-01: un concepto con tarifa solo admite entrada, sin caja destino, en BOB y con cantidad entera; editar un concepto conserva sus roles e importe libre. Qué conceptos se habilitan a AUX depende del criterio de la contadora al clasificarlos (p. ej. alquiler como ingreso libre) | Dirección técnica, tras review Opus |
| 15-dic-2026 | Linear y backlog orientados a datos ficticios: el equipo no carga, migra ni reproduce datos reales; pruebas, demos, UAT y capacitación usan DEMO-01; las DEC-* piden reglas y formatos; los datos reales los carga el sindicato con CFG-01. REP-05 cancelado (sin corrida en paralelo). Detalle en `backlog.md` v1.3 y `linear.md` | CTO |
| 15-dic-2026 | AUX-01: durante la semana ISO 53 se pueden cobrar 54 semanas (las 53 de la gestión más la 1 de la siguiente); recortar habría escondido una semana cobrable | Dirección técnica, tras review Opus |
| 18-dic-2026 | Socios y vehículos: pantallas solo sobre las RPC y vistas existentes (sin migración); el documento completo solo en el formulario de edición plegado; las correcciones admiten «vigente desde»; quitar la línea a un vehículo no se ofrece (la RPC conserva la línea si llega vacía) | Dirección técnica, tras review Opus |
| 18-dic-2026 | El CTO delega la toma de decisiones técnicas del plan (goal: «implementar como fullstack senior… completa potestad en la toma de decisiones siguiendo los estándares del plan»); solo se le consulta lo que exige su intervención (cuentas, accesos) | CTO |
| 18-dic-2026 | Caja diaria: saldo por caja desde la vista `security_invoker` `app.caja_movimiento` (no funciones por fila con `SET search_path`: 894 ms → 14,5 ms con 30 mil operaciones); anulaciones de días anteriores en columna aparte; usuario mostrado por correo | Dirección técnica, tras review Opus |
| 18-dic-2026 | La devolución de ahorros 2026 (28–31-dic) se hace desde el sistema actual: el nuevo arranca en 0 km sin saldos de ahorro; AHO-03 queda en enero. Si la contadora espera hacerlo desde el sistema nuevo, decide el CTO | Dirección técnica (respuesta a DEC-14 de Anett) |
| 18-dic-2026 | El CEO entregó su plan de cuentas V1.0 (262 cuentas). Se adopta como base y reemplaza el borrador propio. V1.1 = V1.0 con 6 códigos cambiados (chocaban con códigos viejos de otro significado), 2 cuentas nuevas en $us y la caja de ahorro activa. Importa y activa en una base local. Falta la contadora (DEC-24 a DEC-26, asignados a Anett). Pendiente en el motor, antes del primer asiento de hojas en producción: reparto por fondo (CC-01) y concepto propio para la nivelación | CTO (pidió revisar y corregir) / dirección técnica (correcciones) |
| 18-dic-2026 | El 28-dic se entrega el alcance completo de P1, sin recorte. Dirección técnica advirtió que el plazo también depende de terceros (producción, respuestas de la contadora, prueba y capacitación) | CTO |
| 18-dic-2026 | Egresos sin retenciones: la contadora confirmó que no las hacen. Salen de la pantalla y de `registrar_egreso`; el motor conserva la capacidad | Dirección técnica |
| 18-dic-2026 | Anett consulta a la contadora en el grupo de WhatsApp y también por medio del CEO | CTO |
| 20-dic-2026 | Respaldo diario en un repo privado aparte, con la conexión de producción como secreto, y segunda copia en Cloudflare R2. Las dos claves de R2 se cargaron con autorización expresa | CTO |
| 20-dic-2026 | «Enforce SSL» activo en producción: la base rechaza conexiones sin cifrar. Se revierte en Supabase, Database, Settings, SSL Configuration | CTO |
| 20-dic-2026 | No se restaura el respaldo antes de cada subida: exigiría la clave privada en GitHub. Lo reemplazan las validaciones del volcado y el simulacro mensual | Dirección técnica, tras review Opus |
| 20-dic-2026 | La clave privada de respaldos queda también en la máquina del CTO, además de sus otras copias | CTO |
| 20-dic-2026 | Reportes: una sola fuente para pantalla, papel y Excel; ingresos y ahorro nunca se suman, ni Bs con dólares. Detalle en `plan-reportes.md` | Dirección técnica |
| 10-dic-2026 | Migración de 3–5 años y módulo DEC-23 quedan en §P5 fuera del calendario hasta aprobar alcance y costo | Propuesta dirección técnica, **pendiente CEO/CTO** |
| 21-dic-2026 | Nada queda planificado para enero: P2 y P3 pasan al 28-dic, incluida la devolución de ahorros (AHO-03). Se le avisó que son 205 puntos y que al ritmo medido entran unos 96; el orden está en [`plan-28-dic.md`](plan-28-dic.md) | CTO |
| 21-dic-2026 | Se elimina Codex del flujo: la revisión queda en `/code-review`, ponytail, seguridad y un Opus con contexto limpio. No queda nada pendiente de pasar por Codex | CTO |
| 21-dic-2026 | Todas las modalidades pagan por semana, con el mismo mínimo de 48 (52 si no compró ninguna), la misma nivelación y el mismo bloqueo. Quien no trabaja paga todas las semanas del tiempo parado | CTO y CEO |
| 21-dic-2026 | Al nivelar no se entrega hoja de ruta: las semanas pasadas salen en un solo recibo; la hoja es solo para la semana actual o la siguiente. La hoja y el recibo son dos papeles distintos | CEO |
| 21-dic-2026 | En el sindicato la única con papel de administración es la contadora. Modifican la contadora, la auxiliar y la secretaría de ahorro (solo ahorro); el delegado ve y vende hojas; los fiscalizadores solo ven; QUIVO también modifica | CEO |

## No verificado
- Reportes (PR #43): impresora real y diálogo de impresión, y el alto de la fila de encabezado en Excel de escritorio. Con Ctrl+P sale la pantalla tal cual; la hoja limpia sale con el botón. REP-01/02 suman el importe bruto: si algún día se registran retenciones, hay que mostrarlas para que cuadre con `/caja`.
- Respaldo (PR #42): restaurar en un proyecto alojado de Supabase, donde `--forzar` podría no tener permiso para vaciar alguna tabla de `auth` (el procedimiento de desastre usa un proyecto nuevo, sin `--forzar`).
- Anulación y arqueo (20-dic): la prueba en rojo en navegador se hizo solo para «anular con cobro pendiente»; los demás arreglos de la revisión se comprobaron con el arreglo puesto. Solo Chrome headless, rol CON y datos de demo. Si se anula mientras el panel «hecho» está abierto y la respuesta se pierde, el panel no cambia hasta reintentar. La pantalla de arqueo no se refresca sola: se entera de que otra persona cerró el conteo en la siguiente acción.

- CTB-02a: tiempo de `crear_asiento` con miles de líneas tras quitar la concatenación cuadrática (antes, 4000 líneas = 4,1 s); (cómo informa PostgREST un error en el COMMIT quedó verificado en AUX-01: HTTP 400 con el código y mensaje originales, y la transacción se revierte entera).
- CTB-02b: tiempos medidos solo en local con 100 mil operaciones cargadas sin triggers (pendientes 0,22 s; lote de 200, 0,34 s). `guardar_caja` contra asientos en curso: sin prueba de concurrencia propia.
- CAT-01: la regla «tarifa pasada rechazada si hay ventas vivas» frente a una anulación en curso se reprodujo a mano en la re-revisión Opus (espera el bloqueo y decide bien en ambos casos); falta como caso j4 del script de concurrencia. Revisión: Opus (NO APTO, corregido; re-revisión APTO), seguridad, `/code-review`, ponytail.
- AUX-01: revisión Opus NO APTO (anular no liberaba la semana si el uso del concepto había cambiado) → corregido, con prueba y mutación; seguridad cubierta por la revisión Opus. El chequeo final de total contra `p_total_esperado` solo está cubierto por mutación. Pruebas de `97_cobro_hoja` pasadas con la fecha simulada en 13 fechas (semana 53, semana 1, fin e inicio de año); el resto de archivos asume la fecha real. `/code-review`, ponytail y seguridad (sin hallazgos ≥8) aplicados. Registrado sin hacer: guarda del kardex con `pg_trigger_depth() > 1` (nit), refactor opcional sugerido por ponytail, gestión o semana fuera de rango en `operacion_linea` responde con el 23514 del CHECK (sin mensaje propio), la corrección del bloqueo de `fijar_uso_concepto` no tiene caso propio en el script de concurrencia.
- AUX-01 pantalla de cobro: probada en Chrome sin cabeza (1366, 1024, 390; cobro con semanas y ahorro, respuesta perdida con Reintentar sin duplicar, Enter sostenido, cambio de vehículo bloqueado en vuelo). Sin probar en navegador: el motivo «entrada» (datos inválidos), el cobro de 54 semanas de punta a punta y el caso en que la recarga tras una respuesta perdida también falla (Descartar queda deshabilitado). Revisión: Opus (APTO con registrables), `/code-review`, ponytail, seguridad y gate de UI aplicados.
- AUX-06 impresión: probada con PDF de la vista de impresión en Chrome sin cabeza (original sin sello, segunda impresión con COPIA, el DOM de impresión queda vacío tras `afterprint`). Sin probar: diálogo real de impresión, cancelarlo (la impresión ya quedó registrada: la siguiente sale COPIA, decisión aceptada), alineación contra el formulario físico y reimpresión desde «Últimos cobros» en el navegador. Pendientes registrados: la línea del vehículo es la actual (no hay historial de línea), el número HR sale sin ceros y el AH con seis dígitos, «TITULAR (SIN SEGURO)» no se imprime. Revisión: `/code-review` (6 hallazgos), ponytail y seguridad (sin hallazgos ≥8), todos aplicados.
- Caja diaria: tests de BD 53 (oráculo independiente `pg_temp.ind`, traspaso USD→Bs anulado otro día, camino definer bajo AUX); pantalla probada en Chrome sin cabeza a 1366, 1024 y 390 (fecha de hoy, inválida y futura). Sin renderizar: saldo negativo y anulaciones previas ≠ 0 (solo tests de BD). Revisión: Opus (NO APTO → corregido → APTO), ponytail + gate de UI. Registrado sin hacer: la zona `America/La_Paz` fija en la página (la base usa `org.zona_horaria`); tarjetas y tabla en dos lecturas separadas (un cobro entre ambas las desalinea hasta recargar); una operación anulada en un día posterior no se marca al mirar el día original; `caja_diaria` suma toda la historia de la caja (28 ms con 30 mil filas; se acota con la apertura de ARQ-03).
- Socios y vehículos (pantalla): probada en Chrome sin cabeza a 1366, 1024 y 760 (alta de persona y vehículo, cambio de placa, transferencia, cobro del vehículo nuevo, error de formulario, baja con aviso, corrección con «vigente desde», corte de red que conserva lo escrito). Sin probar: lector de pantalla real, redirección tras crear persona. Revisión: Opus (APTO; 2 «debe» corregidos), ponytail + gate de UI (3 Must corregidos). Registrado sin hacer: un vehículo de baja no aparece en la ficha de su último titular; `Suspense` sin fallback; la zona horaria fija `America/La_Paz` (`shortcut:` en `src/lib/fechas.ts`).
- UI-01: probado en Chrome sin cabeza (escritorio 1366 y móvil 390); sin lector de pantalla real ni dispositivo táctil. Revisión: Opus (NO APTO, corregido), `/code-review`, ponytail, seguridad y gate de UI.
- Normativa tributaria y laboral boliviana 2026.
- Acceso al servicio web del BCB.
- Si Vercel considera comercial este uso de Hobby (DEC-15).

## Registro de planes cerrados

| Plan | Resultado |
|---|---|
| [`plan-motor-contable.md`](plan-motor-contable.md) | Mergeado: PR #14 y #15 |
| [`plan-socios-vehiculos.md`](plan-socios-vehiculos.md) | Mergeado: PR #23 |
| [`plan-caja-diaria.md`](plan-caja-diaria.md) | Mergeado: PR #24 |
| [`plan-calendario-operativo.md`](plan-calendario-operativo.md) | Mergeado: PR #27 |
| [`plan-configuracion-inicial.md`](plan-configuracion-inicial.md) | Mergeado: PR #28 y #31 |
| [`plan-egresos.md`](plan-egresos.md) | Mergeado: PR #30 |
| [`plan-conceptos-tarifas.md`](plan-conceptos-tarifas.md) | Mergeado: PR #35 |
| [`plan-anulacion-arqueo.md`](plan-anulacion-arqueo.md) | Mergeado: PR #36 |
| [`plan-ingresos.md`](plan-ingresos.md) | Mergeado: PR #39 |
| [`plan-reportes.md`](plan-reportes.md) | Mergeado: PR #43 |
| [`plan-fondos-nivelacion-frecuencias.md`](plan-fondos-nivelacion-frecuencias.md) | Mergeado; las pantallas, en el PR #45 |
| [`plan-libros.md`](plan-libros.md) | Mergeado: PR #46. Sin medir en Vercel: el Excel anual de una cuenta (2,6 MB) contra su límite de 4,5 MB |
| [`plan-ahorro-cambio-bancos.md`](plan-ahorro-cambio-bancos.md) | Mergeado: PR #48. Queda el «Segundo paso» |
| [`plan-kardex-bitacora.md`](plan-kardex-bitacora.md) | Mergeado: PR #49 |
| [`plan-nivelacion-frecuencias-2.md`](plan-nivelacion-frecuencias-2.md) | Mergeado: PR #52. Queda ajustar la regla de 48 y el Canastón según SIS-159 |
| [`plan-cierre-a-banco.md`](plan-cierre-a-banco.md) | Mergeado: PR #53. Quedan el depósito real con su boleta y quién autoriza el ajuste (SIS-172) |
| [`plan-asiento-manual.md`](plan-asiento-manual.md) | Mergeado: PR #54 |
| [`plan-cuentas.md`](plan-cuentas.md), «CTB-10: cómo quedó» | Hecho (SIS-179): Configuración, Plan de cuentas permite agregar, renombrar y apagar cuentas de un plan activo. No apaga una cuenta en uso. |
| [`plan-canaston.md`](plan-canaston.md) | Hecho (SIS-131): requisitos y entrega en Kardex, vista Canastón. Las multas no cuentan hasta cargar 10014, 10035 y 10051. **La cuota o el Pro-Canastón cargados como saldo de apertura no cuentan como pagados:** no cargarlos ahí. Tras cargar los socios, correr `analyze`. Sin probar con el reloj entre el 28 y el 31-dic |
| [`plan-apertura.md`](plan-apertura.md) | Mergeado: PR #68. Por confirmar con la contadora: el ahorro histórico en banco y el de quien ya no es socio |
