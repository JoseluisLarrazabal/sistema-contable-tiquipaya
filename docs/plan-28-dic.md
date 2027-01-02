# Plan de implementación único, hasta el 28-dic

| | |
|---|---|
| Versión | 3, del 27-dic-2026. Incorpora los ajustes del CEO del 23 y del 26-dic y los cambios de Anett aprobados por el CTO el 27-dic |
| Orden del CTO | 24-dic: implementar las mejoras y correcciones del CEO «y adaptarlas al plan de implementación, que quede un solo nuevo plan» |
| Alcance | Todo P1, P2 y P3 al 28-dic: nada queda para enero (CTO, 21-dic) |
| Ajustes del CEO | Contraste punto por punto: [`fuentes/respuestas-ceo-2026-12-23-informe.md`](fuentes/respuestas-ceo-2026-12-23-informe.md). Formato de los libros: [`fuentes/especificacion-libro-diario-ceo-v2.md`](fuentes/especificacion-libro-diario-ceo-v2.md) |
| Estado al 27-dic | **272 de 326 puntos (83 %)**, sin contar los pedidos posteriores al 21-dic, que no tienen puntos. Los 13 puntos del CEO están en producción: [cómo quedó cada uno](fuentes/respuestas-ceo-2026-12-23-informe.md#cómo-quedó-cada-punto-25-dic). También sus pedidos del 26-dic: el módulo «Plan de cuentas» completo, «El día del sindicato», las cajas y bancos con sus nombres y las reglas de activos fijos. **Del alcance original faltan historias asignadas a Anett**, sin rama ni PR al 27-dic: vencimientos y antigüedad de lo que nos deben y debemos (CXC-04, CXP-03); deudas en la ficha del socio y su resumen en Excel (CXC-03, SOC-01, SOC-02); cambios de placa y titular en el Excel del kardex (KAR-04); aportes separados del ahorro (APO-01). Ninguna impide cobrar el 28 |

Este es el único documento que dice qué sigue y en qué orden. Los demás `plan-*.md` describen cómo se construye cada módulo.

## En curso: correcciones de la contadora (28-dic)

Van antes que todo lo que sigue y mandan donde se contradigan. Partes, estado y decisiones: [`plan-correcciones-contadora.md`](plan-correcciones-contadora.md).

## Orden

Los ajustes del CEO van marcados con **CEO**. Dentro de cada bloque, de arriba hacia abajo.

### 1. Antes del primer cobro real (24 al 26)

Lo que, si no está, deja datos mal para siempre o impide trabajar el lunes.

| Historia | Qué | Quién |
|---|---|---|
| CTB-12 · **CEO** | **Hecha.** Glosa completa en los asientos automáticos. Se graba con el asiento y no se cambia | Equipo técnico |
| REP-08 · **CEO** | **Hecha.** Libro Diario con su formato y hasta la gestión completa. Incluye REP-07 | Equipo técnico |
| REP-09 · **CEO** | **Hecha.** Libro Mayor con su formato, por persona y vehículo. Incluye CXC-07 | Equipo técnico |
| ROL-06 · **CEO** | **Hecha.** El delegado solo mira; cobrar queda apagado y se puede habilitar. Antes de crear los usuarios | Equipo técnico |
| BAN-06 y OPE-05 · **CEO** | **Hechas.** Comisiones, intereses y egresos desde el banco | Equipo técnico |
| CXC-05, CC-02 | **Hechas.** Estado de cuenta en Excel e informe a las bases | Equipo técnico |
| Socios y vehículos | **Cargados en producción el 25 y 26-dic:** 967 personas (770 socios activos), 853 vehículos activos y 135 bloqueados como historial. La contadora respondió el 26-dic que todo código «0» está bloqueado: al repetir el programa entran como historial y de las 283 dudas quedan 134 ([respuestas](fuentes/respuestas-contadora-2026-12-26.md)) | Equipo técnico y CTO |
| CFG-03, CFG-04, CAT-04, CAT-05, DEC-42 | Precios, feriados, líneas y datos del sindicato. **Cargado en producción el 25-dic lo que estaba listo** (precios principales, feriados nacionales, 62 conceptos, 46 materiales, 6 cajas, 6 fondos); faltan 52 filas por validar | Anett |
| ARQ-09 y COM-04 | **Hechas** (25-dic): arqueos juntos con nombres para firmar y tres firmas en los pagos | Equipo técnico |
| AHO-06 | **Hecha** (25-dic): ahorro habitual por socio, y camioneta por mes | Equipo técnico |
| ARQ-08, ID-05, OPE-03 | Correcciones de la contadora | Anett |
| OPE-04, CXC-06, CXC-08 | **Hechas.** Egresos sin elegir fondo, plan de pagos y nueva fecha del saldo. Parten de los PR #93, #95 y #96 de Anett | Equipo técnico |
| QA-01 | **Hecha.** Prueba de VAL-09 y [tabla de trazabilidad](entrega/qa/QA-01-trazabilidad.md). T13 se cubrió el 28-dic con EXT-04 | Equipo técnico |

### 2. Primera semana de uso (26 al 28)

| Historia | Qué | Quién |
|---|---|---|
| CTB-08 | **Hecha.** Número de la boleta de cada depósito del cierre del día: lo anota la contadora en «Movimientos del banco», al volver del banco | Equipo técnico |
| AHO-05, AHO-04 · **CEO** | **Hechas.** Ahorro hasta el 30-nov y desde la semana 1; en medio solo Contabilidad, con motivo. Avisos de plazo del ahorro (15 días antes) y del Canastón (30 días antes) en Cobrar, para la contadora y la auxiliar | Equipo técnico |
| CAJ-02 · **CEO** | **Hecha.** Cambiar la fecha del pase a banco por fuerza mayor | Equipo técnico |
| OPE-06 · **CEO** | **Hecha.** Garantías: recibir, devolver y retener una parte | Equipo técnico |
| CTB-13 e INV-03 · **CEO** | **Hechas.** Ajustes controlados: por cobrar, por pagar, ahorro e inventario | Equipo técnico |
| AHO-07 | Pase a banco con glosa editable, también del ahorro. Construido el 25-dic por el equipo técnico | Equipo técnico |
| KAR-09 | Mueve dinero: diseño con visto bueno antes de programar | Anett |
| CXC-03, CXC-04, CXP-03, SOC-01, SOC-02 | Cartera, vencimientos y ficha del socio | Anett |
| COM-01 | **Hecho en el sistema.** Recibos de cobro, ahorro, materiales y otros ingresos en rollo de 80 mm, elegible por puesto. Impresora del sindicato: Epson TM-T20IV-L; formato ajustado sobre papel el 28-dic. La devolución de ahorro también va en rollo, con sus tres firmas | Equipo técnico |
| QA-03, QA-06 a QA-10, IMP-01, CAP-01 | Pruebas con cuentas hechas a mano y capacitación | Anett |
| CFG-02 | **Hecha.** A qué fondo va cada concepto, en una pantalla y con fecha ([`plan-distribucion-fondos.md`](plan-distribucion-fondos.md)) | Equipo técnico |
| FON-01 | **Hecha y rehecha el 28-dic.** El traspaso entre fondos es analítico, sin asiento ni cuenta (CTO, 28-dic, [`plan-fondos-analiticos.md`](plan-fondos-analiticos.md)): pantalla «Fondos» en el menú, con el saldo de cada fondo, el traspaso, su anulación y la constancia en carta que firman el responsable de caja y el delegado. No toca el libro, las cajas, los bancos ni los reportes contables | Equipo técnico |

### 3. Los cinco estados financieros y el cierre

El CEO pide que el mismo registro alimente los cinco. No hacen falta el lunes: el primer uso es el cierre de la gestión 2026.

| Historia | Qué |
|---|---|
| EF-10 | **Hecha.** Los rubros salen del plan de cuentas. Cambiarlos no altera lo ya emitido, que es una copia fija |
| EF-03, EF-04, EF-05 · **CEO** | **Hechas.** Flujo de efectivo, cambios en el patrimonio y notas ([`plan-estados-financieros.md`](plan-estados-financieros.md)) |
| CTB-09, CTB-05 | **Hechas:** ajustes, cierre de gestión y traslado del resultado ([`plan-cierre-gestion.md`](plan-cierre-gestion.md)) |
| EF-32, EF-33 | **Hechas:** revisión, aprobación y emisión por QUIVO |
| EF-07, EF-08 | Reportes por periodo de ingresos, egresos y ventas de materiales, con Excel: publicados el 27-dic (#146). Los cierra Anett al revisarlos |

### 4. Conciliación, dólares y subcuentas

| Historia | Qué |
|---|---|
| CTB-11 · **CEO** | **Hecha.** Código propio para la subcuenta de cada socio y vehículo. Cada persona y cada vehículo recibe un número fijo que pone la base; con el código de la cuenta forma el de su subcuenta: `1120103-0007` es la persona 7 y `1120103-0007-0012`, su vehículo 12. El vehículo separa solo en las cuentas de deudas por cobrar: ahí `-0000` es lo que no corresponde a ningún vehículo y el código corto es el total de la persona. «Contabilidad», «Subcuentas» da el saldo de cada una, con total por propietario, y abre su Mayor. El plan no crece con una cuenta por socio |
| BAN-03, BAN-04, BAN-05 | **Hechas** (24-dic). «Contabilidad», «Conciliación bancaria»: relacionar el extracto con los libros, explicar lo que falta en cada lado y cerrar con diferencia cero. La cerrada se imprime o baja en Excel con su extracto; Administración la reabre y la versión anterior se conserva. No crea asientos. Migración `20270206200000`, prueba 184 |
| FX-02, FX-03 | **Hechas** (24-dic). Ajuste por tipo de cambio de los saldos en dólares y custodia ([`plan-ajuste-cambio.md`](plan-ajuste-cambio.md)). Migración `20270206500000`, prueba 187. «Otros ingresos» cobra en dólares y los recibos dicen la moneda: migración `20270206600000`, prueba 188 |
| DEC-17 | Préstamos en dólares |
| CTB-07 | **Hecha** (24-dic). Cambio de versión del plan de cuentas: los saldos pasan con asientos, por socio, fondo y deuda ([`plan-cambio-plan.md`](plan-cambio-plan.md)). Migración `20270206400000`, prueba 186 |
| KAR-04, APO-01 | Kardex y aportes |

**Pedidos del CEO (26-dic):** «Plan de cuentas» como módulo propio, con contraseña, alta a mano y subcuentas que aparecen solas en cobro: **hechas sus cuatro partes** (27-dic, [`plan-modulo-plan-cuentas.md`](plan-modulo-plan-cuentas.md)). Reglas de activos fijos y depreciaciones: **hechas sus cuatro etapas** ([`plan-activos-reglas-ceo.md`](plan-activos-reglas-ceo.md)). «El día del sindicato» en Resumen: **hecho** ([`plan-dia-sindicato.md`](plan-dia-sindicato.md)).

**Cambios de Anett (PR #140, aprobados por el CTO el 27-dic):** publicados por partes (#142 a #144 y #146 a #149): rediseño, arqueo, fichas y reportes por periodo, mínimo de 27 hojas, «Otro…», planillas y reposición de material. Lo que quedó distinto está en el comentario de cierre del PR.

### 5. Lo último en entrar, y lo primero en quedar fuera

| Historia | Qué |
|---|---|
| ACT-02, ACT-03 | **Hechas** (24-dic). Depreciación por línea recta que el sistema calcula y Contabilidad registra, venta y baja con su asiento, historial y reporte comparado con los libros: [`plan-activos.md`](plan-activos.md). Migración `20270206300000`, prueba 185 |
| PLA-01 a PLA-04 | **Hechas** (27-dic): registro de trabajadores, planilla, aguinaldo y finiquito: [`plan-planillas.md`](plan-planillas.md). Migraciones `20270209100000` a `20270209300000`, pruebas 214, 189 y 190 |
| EXT-01 a EXT-04 | **Hechas EXT-01, EXT-02 y EXT-04** (28-dic): la tasa del día se toma sola del BCB y, si falla, se escribe a mano ([handoff](handoff.md)). Migración `20270210600000`, prueba 227. **Falta EXT-03** (UFV) |
| SEG-02 | **Hecha** (24-dic): descargas de Excel en la bitácora, historial que nadie borra desde el sistema y quién tiene acceso de dueño a la base ([`respaldo.md`](respaldo.md)). Migración `20270206650000`, prueba 191 |
| COM-02 | **Hecha** (24-dic): del número de un recibo a su asiento y su operación, con los anulados visibles. Sin archivos adjuntos. Migración `20270206660000`, prueba 156 |
| DASH-01 | **Hecha** (25-dic): «Resumen», con los saldos y lo que hay que atender. Sin migración |
| SEG-04 | **Cumplida sin código:** ninguna gestión se retira de la base ([`respaldo.md`](respaldo.md#gestiones-anteriores)) |
| EF-06, SEG-01, BEN-01 | Indicadores y datos del usuario: publicados el 27-dic (#146). El bono de cumpleaños ya se paga como egreso; falta la regla para impedir el pago doble |
| QA-04 | **Construida** (25-dic): la gestión completa del capítulo 9 da sus mismos saldos y estados ([detalle](entrega/qa/QA-01-trazabilidad.md#gestión-simulada-completa-qa-04)). Prueba 192 |
| Día completo | **Hecho** (27-dic): un día entero y el paso a 2027, en una copia local con la configuración real; cuadra con la cuenta a mano. Dos fallas halladas y corregidas ([handoff](handoff.md)). El mismo día se probaron el pase a banco, la conciliación, los dólares, la planilla y el finiquito: cuadra; salió que una deuda no se podía pagar desde el banco, y se agregó |
| IMP-02 | Manual y acta. QA-02 queda cubierta por QA-04 |
| RSK-01 a RSK-08 | Reskin con la línea gráfica de QUIVO (CTO, 25-dic): **publicado el 27-dic** (#142, [`plan-reskin-quivo.md`](plan-reskin-quivo.md)). Proyecto P5 en Linear, SIS-224 a SIS-231. Referencia: repositorio privado `Quivo-enterprise/Quivo-UI-UX`. Se traen los valores de sus tokens, no su código: este repositorio es público. No cambia lo impreso ni el orden de los libros |

**Cierre de la gestión:** DOC-01 mantiene el informe contable y la guía al día con cada cambio unido.

## Riesgo

**Decisión del CTO, 24-dic:** entra todo para el 28. Anett termina 62 puntos y el equipo técnico 43, más el cierre de gestión; el reparto con fechas está en [`linear.md`](linear.md). Referencia del ritmo: entre el 18 y el 21-dic se construyeron unos 16 puntos por día. Los controles y las pruebas no se recortan para ganar tiempo.

Las pruebas automáticas de GitHub funcionan desde que el repositorio es público. Lo que sigue detenido por la facturación de la cuenta es el **respaldo diario**, que corre en un repositorio privado: el último automático bueno es del 23-dic. Hasta que se resuelva, se hace uno a mano antes de cada cambio en producción.

## Detalle de los ajustes del CEO

REP-07, CXC-07 y OPE-05 estaban a nombre de Anett y sin empezar. Las toma el equipo técnico porque reescriben las mismas funciones que REP-08, REP-09 y BAN-06; dos personas sobre la misma función ya duplicaron trabajo en los PR #88 y #90. A Anett le quedan DEC-43 (preguntas a la contadora) y QA-10 (comprobar los libros con cuentas hechas a mano).

### Glosa (CTB-12)

1. La arma la base al contabilizar, con lo que ya está registrado: concepto, semanas y gestión, placa a la fecha del recibo, detalle escrito por quien registró y número de comprobante con año.
   - Hoja: «Por concepto de venta de hoja de ruta, semana 2, gestión 2027, placa 1234ABC, según recibo HR-2027-000001.»
   - Egreso: «Por concepto de material de escritorio: <glosa de la contadora>, según comprobante EG-2027-000001, respaldo Factura 123.»
2. **El nombre del socio no va en la glosa.** El texto no se puede cambiar después; el nombre sale de la línea del asiento, donde ya está.
3. No se reescribe ningún asiento existente. En producción no hay ninguno.

### Libro Diario (REP-08)

1. Diez columnas en este orden: fecha contable, N.º de asiento, tipo, N.º de comprobante, código, cuenta, glosa, Debe, Haber, fondo. Los datos del asiento van solo en su primera línea.
2. Subtotal por asiento y total general. Un asiento sí y uno no llevan fondo de color; además los separan una línea y el subtotal, para que se distingan en blanco y negro.
3. Los fondos salen detallados. «Agrupar fondos» y «Ocultar columna Fondo» son opciones de vista y no cambian los importes.
4. Consulta por gestión: mes, trimestre, gestión completa o fechas. Filtros: tipo, origen (automático o manual), cuenta, fondo o «sin fondo», y búsqueda por glosa, placa, socio o comprobante. El asiento sale siempre entero.
5. **Volumen.** Con 60.000 asientos ficticios en un año (200.000 líneas), traer todo de una vez tarda 6,9 s y pesa 43 MB; la base corta a los 8 s. Por eso la pantalla va por páginas de asientos enteros y el Excel se arma mes por mes. Un PDF de un año así son miles de hojas: se imprime por mes o trimestre.
6. Excel con dos hojas: la presentación con subtotales y los datos planos, con fecha, número, tipo, comprobante y glosa repetidos en cada línea.
7. La gestión es la del año de la fecha contable. Una hoja de 2027 cobrada el 29-dic-2026 está en el Diario de 2026, y su glosa dice «gestión 2027».

### Libro Mayor (REP-09)

Tarjeta de la cuenta con su naturaleza; saldo anterior, total Debe, total Haber y saldo final; columnas fecha, asiento, comprobante, glosa, Debe, Haber, saldo (D o A) y fondo opcional; filas alternas; aviso de saldo consistente o contrario. Filtro por persona y por vehículo. La suma de los Mayores por persona da el Mayor de la cuenta.

### V3 del CEO (REP-10, REP-11, REP-12)

El CEO la mandó al grupo el 23-dic y llegó al equipo técnico el 25. Cambia el encabezado, los niveles, los subtotales de Sumas y Saldos y los exportables: [`plan-libros.md`](plan-libros.md#cómo-quedó-la-v3-rep-10-rep-11-y-rep-12-25-dic).

### Verificación

- Los nueve criterios de la sección 7 de la especificación y los seis de la 9, uno por uno: los tres asientos del ejemplo suman 1.150,00 en Debe y Haber.
- pgTAP de cada función nueva, matriz de roles y la medición con 60.000 asientos.
- Navegador a 1366 y 390 px, PDF y Excel leído por dentro.

### Cómo quedó (glosa y libros)

- Migraciones `20270131100000_glosa_asientos` y `20270131200000_libros_formato`, pruebas 158 y 159. Lectura en `contabilidad/datos.ts`; textos y periodos en `src/lib/libros.ts`.
- La glosa no lleva el nombre del socio ni el motivo de salud o la carta de una devolución anticipada. Los asientos que no mueven caja (condonar, dar de alta una deuda) conservan su glosa corta.
- Tres límites medidos con 60.000 recibos: el Diario se ve de a 100 asientos (0,4 s); el Excel del Diario llega a **20.000 asientos** porque armarlo entero pide 1,9 GB de memoria, y pasado eso se baja por trimestre o mes; se imprime de una vez hasta 15.000 líneas. El Mayor del año de la cuenta más movida tarda 4,2 s, y la base corta a los 8.
- La búsqueda mira la glosa desde el comienzo de una palabra («ana» no trae «semana») y encuentra por socio, placa, cuenta, número de asiento, código de deuda y comprobante con año o como en el papel.
- Un asiento de apertura con las deudas de muchas personas no cita el código de ninguna; en el Mayor cada línea dice el de su deuda.
- Los recibos y comprobantes se imprimen con el mismo número que el Diario, «HR-2027-000001». La hoja de ruta preimpresa no cambia. En Correcciones se puede escribir con el año o sin él (migración `20270201700000`, prueba 156). En pantalla los recibos siguen sin año: son los del año en curso.

### Movimientos del banco y egresos por banco (BAN-06, OPE-05): cómo quedó

- **Egresos** ofrece a Contabilidad el banco general en bolivianos en «Sale de». El respaldo tiene que llevar el número del cheque o de la transferencia. El banco de ahorros no paga egresos. Desde el 27-dic lo mismo vale para pagar una deuda (sueldo, finiquito, proveedor, garantía) en CxC y CxP.
- **Cajas y arqueo, «Banco»**: comisión, interés y depósitos directos en el banco general (se dice quién depositó). El banco de ahorros solo admite su comisión, su interés y traspasos. Registra Contabilidad; Administración puede además imprimir y anular; los que miran ven la lista. Si el concepto no tiene fondo propio, se elige.
- Son dos usos nuevos de concepto, «comisión que cobra» e «interés que abona», uno por organización, con importe libre. Los crea la contadora en Conceptos: sin ellos la pantalla avisa.
- Entra con la **fecha del extracto**, aunque ese día ya esté cerrado, mientras el mes siga abierto: el banco no se arquea y el cierre del día es de las cajas. No abre un día por cerrar. Anterior al saldo de apertura de esa cuenta se rechaza: el saldo ya lo incluye. Del mismo día de la apertura se admite: hay que mirar si el saldo ya lo contaba.
- Anularlo lleva la **misma fecha** mientras ese mes siga abierto; con el mes cerrado, la de hoy.
- Los reportes «Ingresos por documento» y «Resumen de ingresos» suman lo que entró por el banco y permiten separarlo.
- Un egreso por banco sin cuenta contable se rechaza; desde la caja sigue quedando pendiente.
- La misma cuenta, concepto, fecha, importe y referencia dos veces se rechaza y dice con qué comprobante se registró.
- **Omitido:** pagar o cobrar deudas por banco (el camino es traspasar a la caja y pagar) y las cuentas en dólares. El interés del banco de ahorros queda en esa cuenta: no se puede cruzar al banco general por traspaso.
- Migración `20270201100000_banco_movimientos`, prueba 160.

### Cambiar la fecha del pase a banco (CAJ-02): cómo quedó

- **Dónde:** Cajas y arqueo, Cierre del día, último cierre, «Cambiar la fecha». Contabilidad y Administración, con motivo. Propone el siguiente día hábil.
- **Qué hace:** en un solo paso anula el pase con su asiento inverso **en su misma fecha** y registra otro igual con la nueva, con número propio. Quedan enlazados, y la glosa del nuevo dice de qué cierre es, qué fecha tenía y por qué cambió. Ningún asiento se edita.
- **Mientras tanto** el dinero figura en la caja, que es donde está. Los días entre el cierre y la nueva fecha no se cierran por separado: entran en el cierre de ese día, igual que un fin de semana.
- **Se rechaza:** un día en que el banco no atiende, antes del cierre o a más de 30 días, un mes cerrado, un pase cuyo día ya se cerró, y si el banco ya usó ese dinero.
- **Feriado cargado tarde:** al guardarlo avisa qué pase cae en ese día y dónde moverlo; no lo mueve solo.

### Garantías de alquiler (OPE-06): cómo quedó

Migración `20270201400000_garantias`, prueba 163. No hay módulo nuevo: una garantía es una deuda por pagar de Cuentas, en `2140103` (o `2140104` en dólares), que ya impide devolver más de lo recibido o dos veces.

- **Recibir:** Cuentas, Nueva deuda, «Garantía o préstamo recibido». Debe caja, Haber garantías. El departamento va en la descripción y el fin del contrato en el vencimiento.
- **Ver las abiertas:** Cuentas, Por pagar, filtro por cuenta. Dice quién, cuánto y desde cuándo. Su saldo es el del Mayor de la cuenta (lo exige la prueba).
- **Devolver:** desde la ficha, todo o una parte.
- **Retener:** «Retener una parte», con importe, motivo, cuenta de ingreso y fondo. Sale un solo asiento: Debe garantías 1.000, Haber caja 800, Haber ingreso 200. El comprobante muestra los tres importes y la glosa dice por qué se retuvo.
- **Retener todo** no mueve dinero: se hace con «Condonar».
- Los conceptos `10015` y `EG-6110601` dejan de cargarse: con la cuenta marcada, una garantía no puede entrar ni salir por otro lado.
- **Decisión:** la cuenta del ingreso por daños se elige al retener, entre las de ingreso, y no se fija en Configuración: son pocos casos y pueden ser cuentas distintas. Anett indica cuál usar en DEC-43; se propone `4310101`.
- **Límites:** solo se retiene en bolivianos. Lo retenido no aparece en los reportes de cobros, porque ese día no entró dinero; sí en el Diario, el Mayor y el Estado de Resultados.

### Ajustes contables controlados (CTB-13, INV-03): cómo quedó

Migración `20270201500000_ajustes_controlados`, prueba 164. Cada cuenta con detalle tiene su ajuste (desde los [asientos extraordinarios](plan-asiento-manual.md#asientos-extraordinarios-cto-28-dic-2026) el asiento manual también la admite, con alerta, pero no toca el detalle), que mueve a la vez el libro y el detalle. La prueba exige, después de cada ajuste, que el detalle sume el saldo de la cuenta.

| Cuenta | Ajuste | Dónde |
|---|---|---|
| Por cobrar, por pagar, garantías | El saldo pasa a otra cuenta o a otra persona, en un solo asiento. Lo pagado queda en la deuda vieja; la nueva hereda las cuotas que faltan. Se anula mientras la nueva no tenga movimientos; después, se pasa de vuelta. Una multa trasladada sigue bloqueando el Canastón | Ficha de la deuda |
| Ahorro | Un depósito cargado a otro socio: recibo nuevo al correcto y anulación del otro, en la misma caja y a la vez. Quedan enlazados | Consulta de ahorros |
| Inventario | Se escribe lo contado; el sistema calcula la diferencia al costo promedio. Cubre faltante, sobrante y daño: cambia la cuenta que se elige. Desde INV-04 también se corrige el valor sin tocar las unidades ([`plan-inventario.md`](plan-inventario.md#ajuste-de-valor-inv-04-sis-223-25-dic)) | Materiales, «Contar y ajustar» |
| Caja y banco | Ya estaban: arqueo, traspasos y movimientos del banco | Caja |

- **Motivo:** obligatorio en todos. **Respaldo:** obligatorio en deudas e inventario; salen en la glosa. En el ahorro el respaldo son los dos recibos.
- **Marcados como «Ajuste»** en el Diario: deudas e inventario. El del ahorro sale como recibo y anulación, porque el saldo de cada socio se lleva por recibos.
- **Corregir el importe de una deuda con pagos:** de menos, con «Condonar» contra la cuenta donde nació; de más, con una deuda nueva por la diferencia. No se construyó otra pantalla.
- **Mínimo de inventario:** se fija por artículo y la lista de Materiales marca los que están por debajo.
- **Asiento manual:** desde los [asientos extraordinarios](plan-asiento-manual.md#asientos-extraordinarios-cto-28-dic-2026) ofrece también estas cuentas; al elegir una sale la alerta y dónde se ajusta. Ya no existe «¿No encuentras una cuenta?».
- **Fuera:** una deuda de hojas no se pasa (se anula y se reconoce de nuevo); al cambiar de persona, la deuda nueva queda sin vehículo; un ahorro ya devuelto no se mueve.

### Ahorro habitual (AHO-06) y camioneta por mes: cómo quedó

- **Habitual:** un monto por semana y por persona. Se pone al registrar a la persona (opcional, en la misma transacción), en su ficha, en «Ahorros», «Ahorro habitual», o desde Cobrar con «Guardar como ahorro habitual». Lo cambian los mismos roles que registran ahorro. Quitarlo deja el importe vacío y queda en la bitácora.
- **En Cobrar** (solo hoja de ruta): propone semanas × habitual, editable; lo escrito a mano no se pisa y vale solo para ese cobro. «Guardar como ahorro habitual» no cambia lo que se está cobrando. No se propone con el talonario ni con la recepción cerrada.
- **Qué semanas cuentan:** las marcadas cuyo lunes es igual o posterior al inicio, aunque se paguen antes (CTO, 25-dic: «dejamos que paguen antes, pero cuenta desde la fecha de enero»). El 28-dic, con la semana 1 y la 2 marcadas: 1 × habitual; las atrasadas de 2026 no suman. La ayuda del campo dice cuántas contó. «Guardar como habitual» divide entre esas mismas (si ninguna cuenta, entre las marcadas).
- **Desde cuándo:** el primer lunes de enero de la gestión, desde 2027 (`app.inicio_ahorro`): 04/01/2027. Antes de ese día se puede pagar igual; la ayuda dice desde cuándo cuenta. La gestión 2027 empieza el 28-dic-2026, así que la semana 1 nunca suma. La regla se repite cada año (2028: 03/01).
- **Sin caja o permiso de ahorro** (varias cajas y ninguna asignada, o el concepto no habilita el rol): no se propone nada, para que la venta de la hoja no se frene. Si se escribe a mano, sale el error de siempre.
- **Titular con otro vehículo de hoja de ruta:** la ayuda dice «Tiene otro vehículo: revisa si ya ahorró esta semana». No bloquea ni descuenta.
- **Responsables:** la pantalla muestra a la contadora y a la auxiliar (Administración y Contabilidad ven también a la secretaría) con su caja principal y de ahorro en bolivianos; se asignan en Configuración, «Cajas».
- **Camioneta:** paga por mes, con una casilla por mes; las semanas sueltas quedan plegadas. El precio sigue siendo por semana y la base no cambió. La semana 1 que empieza en diciembre cuenta en enero. Ya no se marca sola la semana en curso. `M` marca el siguiente mes con algo por pagar, con sus atrasadas. Si el servidor solo da parte de un mes, dice «2 de 5 semanas; el resto se cobra más adelante» y no lo muestra pagado. «Cobrar» sin nada marcado pide elegir.
- **Al publicar:** aplicar la migración `20270206690000` junto con el código. Mientras falte, la ficha de la persona sale sin la sección; «Ahorro habitual» avisa que no pudo leer y el alta con monto falla sin guardar nada.

### Precio editable en Cobrar (CTO, 25-dic): cómo quedó

- **Qué hace:** Cobrar sigue proponiendo la tarifa, y quien cobra puede escribir otro precio en la misma pantalla, para hoja de ruta, radiomóvil, camioneta, volqueta y nivelación. Vale solo para ese cobro y para todas las semanas marcadas, también las atrasadas; el ahorro va aparte. La tarifa no cambia.
- **Quién:** Administración, Contabilidad y la auxiliar (CTO, 25-dic: autorizado sabiendo que la auxiliar puede cobrar menos sin dar motivo). El delegado no.
- **Rastro:** la línea guarda la tarifa que regía (`operacion_linea.precio_tarifa`) y la glosa del asiento dice los dos precios. No pide motivo. El recibo y los reportes muestran lo cobrado, sin marca.
- **Reparto por fondo:** en proporción al de la tarifa, al centavo; la suma es siempre lo cobrado (a Bs 100: 63,33 / 20,00 / 3,33 / 6,67 / 6,67).
- **Límites:** de Bs 0,10 a 999.999,99, con hasta dos decimales. Una gestión ya registrada como deuda se cobra completa.
- **Talonario:** Contabilidad puede registrar un recibo de contingencia con otro precio, aunque lo haya cobrado el delegado: el dinero ya entró.
- **En producción desde el 25-dic** (PR #127, migración `20270206900000`, prueba 196).

## Lo que no depende del desarrollo

| Qué | Quién | Hasta |
|---|---|---|
| Permiso para unir y para actualizar la base de producción | CTO | Dado el 27-dic mientras no haya operaciones; desde el primer cobro real, cada vez |
| Correr `pnpm cargar:configuracion --aplicar` (14 conceptos a importe libre) | CTO | Antes del primer cobro |
| Imprimir una hoja de ruta sobre el formulario real | CTO | Antes del primer cobro |
| Autorizar que la auxiliar cobre la reposición de material escribiendo el importe, como pidieron el CEO y la contadora el 22-dic | CTO | **Autorizado y publicado el 27-dic** (#155, migración `20270209900000`). Se deshace en Configuración, Conceptos, `10016`, «Solo Contabilidad» |
| Pago de GitHub: el respaldo diario automático está parado desde el 24-dic | CTO | Cuanto antes; mientras tanto, respaldo a mano |
| Valores y cuentas de planillas (SIS-175); fondo de las categorías de activos (las vidas útiles se cargaron el 28-dic con el D.S. 24051); preguntas de conceptos | Contadora, por Anett | Antes de la primera planilla y de la primera depreciación |
| Precios menores que faltan, bancos (CFG-03, DEC-42). Los precios principales y los feriados nacionales de 2027 ya están listos | Contadora, por Anett | 26-dic al mediodía |
| Aclarar las 134 filas dudosas que quedan de la lista de socios | Contadora | Antes del 28-dic |
| Modelo de la impresora térmica y formulario preimpreso | Contadora, por Anett | 26-dic |
| Talonario de contingencia impreso | Sindicato | 27-dic |

Sin respuesta en la fecha se usa la propuesta escrita en cada tarea, y se ajusta por configuración.

## Días que faltan

| Día | Qué |
|---|---|
| 24 y 25 | Bloque 1 |
| 26 | Bloque 1 cerrado, datos ficticios de un día completo. **Desde la noche solo entran correcciones en lo que se usa el lunes** |
| 27 | Carga de la configuración (la corre el CTO), usuarios, cajas, series y ensayo |
| 28 | Arranque |

## Reglas para llegar

- Como máximo tres ramas a la vez. Dos ramas no reescriben la misma función de base de datos.
- Los controles no se recortan.
- Cada corte deja el handoff al día, con rama y siguiente paso.
- Si un bloque se atrasa más de un día, se avisa al CTO ese mismo día.

## Cómo quedó

Se completa al cerrar cada historia.

## Pase a banco con glosa y ahorro al banco (AHO-07): cómo quedó

Pedido de la contadora (23-dic, chat y apuntes de Anett, punto 5). Migración `20270206695000`, prueba 194.

- **Glosa:** en «Cajas y arqueo», «Cierre del día», cada pase de caja a banco muestra su glosa ya escrita («Pase del cierre del día …») y se puede cambiar antes de cerrar, hasta 150 caracteres. Vacía, queda la propuesta. El asiento agrega solo las cajas y el número de comprobante.
- **Sin botón aparte:** el asiento nace al confirmar el cierre, en el mismo paso. Con un botón separado, el día podría quedar cerrado y el dinero todavía en la caja.
- **Ahorro:** una caja de ahorro contada y con el arqueo cerrado pasa sola a su banco de ahorros. Sin contar no pasa y no frena el cierre. El banco se elige en Configuración, «Traspasos y ahorro en dólares». La base rechaza cruzar ahorro e ingresos.
- **Fecha:** se cambia después del cierre con «Cambiar la fecha», que ya existía, y conserva la glosa.
- **Para devolver ahorro en efectivo** hay que traer dinero del banco de ahorros a la caja con un traspaso, porque la caja ya no lo acumula.
- **Devoluciones que caen entre el cierre y el pase:** en el cierre, cada caja de ahorro contada tiene una marca «Pasar … al banco»; sin la marca, el dinero se queda en la caja ese día. En campaña se puede quitar el destino de la caja. Si después del día que se cierra ya salió ahorro, pasa solo lo que queda y el cierre no se traba. Si además faltaba dinero, el faltante queda en el libro para regularizarlo.
- **Reintento con otra glosa:** si se cortó la conexión y el día ya se había cerrado, el sistema avisa que quedaron la glosa y los pases del primer envío; no los cambia.
- **Límite conocido:** mover la fecha de un pase impide otro precierre hasta esa fecha, también si el pase es de ahorro. La pantalla lo dice.
- **Diferencia con el pedido:** la contadora pidió cambiar la fecha antes de confirmar; se cambia después, con motivo.
- **En producción**, las cajas de la Contadora y la Auxiliar pasan solas desde `20270311000000` (1-ene-2027). Las del Delegado y de Secretaria siguen sin banco de destino.
- **No incluido:** cambiar el concepto del pase. La contadora lo nombró en el chat, pero un pase solo puede ser caja contra banco.

## Arqueos juntos y tres firmas (ARQ-09, COM-04): cómo quedó

Pedido de la contadora (25-dic). Migración `20270206698000`, prueba 195.

- **Arqueos juntos:** en «Cierre del día», «Imprimir los arqueos del día» saca en un solo trabajo (PDF del navegador) los arqueos cerrados de todas las cajas, durante el precierre y en el «Último cierre». Dice qué cajas no salen: las que tienen dinero sin arqueo cerrado y las contadas sin cerrar. Cada arqueo ocupa al menos media hoja carta y no se parte entre dos; con muchos cortes sale uno por hoja, y uno con decenas de anulaciones puede ocupar más de una.
- **Nombre de quien firma:** ADM lo escribe en Configuración, «Usuarios»; el delegado que supervisa, en Configuración, «Traspasos y ahorro en dólares» (CON o ADM). Solo ficticios en pruebas y demo. Sin nombre, la línea queda como antes.
- **Delegado al reimprimir:** cada arqueo guarda al cerrarse el nombre del delegado de ese momento; si cambia, los cerrados conservan el suyo. Un arqueo cerrado sin nombre cargado queda con la línea en blanco; sin cerrar, muestra el de hoy. El nombre del responsable es el vigente del usuario que contó: cada persona usa su propia cuenta.
- **Caja del delegado:** «Entregué conforme» lleva el nombre del usuario VEN que tiene asignada la caja (vigente al imprimir); sin nombre cargado, en blanco. Nunca el supervisor configurado.
- **Tres firmas:** egresos, préstamos entregados, pagos de deudas, devolución de ahorros, comisiones del banco y otros ingresos en carta llevan «Firma Interesado» (nombre y C.I.), «Autorizado» y «Responsable» (quien cobró; en lo pasado del talonario, no quien lo pasó). El C.I./NIT sale solo si quien imprime ve datos personales: en el recibo de la auxiliar queda en blanco.
- **Sin comprobante hoy:** la compra de materiales al contado, el ajuste por faltante y los pases o traspasos (estos llevan su constancia, sin cambios). Rollo de 80 mm y hoja de ruta, sin firmas; en rollo solo las lleva la devolución de ahorro (28-dic).
