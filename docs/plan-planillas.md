# Planillas, aguinaldo y finiquito (PLA-02, PLA-03 y PLA-04)

Trabajadores, conceptos y parámetros con vigencia son PLA-01 (SIS-88), de Anett (PR #140). Se rehicieron con los nombres acordados y sus reglas; ver «Cómo quedó».

## Qué pidió cada quien

- **Contadora (17-dic) y CEO (22-dic):** planilla básica, **sin impuestos** ni bono de antigüedad. Boleta de pago con el formato enviado, en rollo de 80 mm y en carta (desde el 28-dic, solo media hoja carta: ver abajo). El aguinaldo usa la misma boleta. El finiquito toma la planilla del mes y las del año, en el formulario del Ministerio de Trabajo.
- **CEO (10-dic, DEC-09):** ningún porcentaje ni monto en el código; un cambio de parámetros no altera meses aprobados; aprobar genera la obligación; pagar después no repite el gasto.
- Solo Contabilidad y Administración ven y registran, controlado en la base.

## Planilla mensual (PLA-02 y PLA-03)

1. Se abre la planilla de un mes. Entran quienes trabajaron algún día de ese mes.
2. Por trabajador: días (30 por mes completo; el sistema propone los que salen de la fecha de ingreso o retiro), más ingresos y descuentos por concepto.
3. **Haber del mes = haber básico vigente ÷ 30 × días.** Si el haber cambió dentro del mes, cada tramo se paga con su haber (mes de 30) y se redondea una sola vez: 3.100 que pasa a 3.700 el 16 de febrero da 3.400. En un mes así no se admiten días escritos a mano: se vacían, y una falta se anota como descuento. Un concepto en porcentaje se calcula sobre el haber del mes si suma, y sobre el total ganado si descuenta.
4. Los errores se muestran en la fila: sin haber, sin parámetro, descuentos mayores que lo ganado, deuda sin saldo o posterior a la fecha del asiento. Con un error no se aprueba. Un haber menor al salario mínimo, o un descuento sin deuda elegida cuando la persona debe algo, son avisos: no frenan.
5. **Aprobar** compara el cálculo completo que se vio en pantalla (no solo el total), congela los datos usados (haber, días, porcentajes, importes, cargo) y registra un solo asiento: gasto por fondo contra **una deuda por pagar por trabajador** (`2130101`), más lo retenido.
6. **El pago** es el de cualquier deuda: baja la deuda y la caja, sin otro gasto. Se hace desde la planilla aprobada o desde Cuentas. La planilla muestra cuánto falta pagar.
7. **Anular** con motivo revierte el asiento. Si ya hay pagos, primero se anulan los pagos. Si el mes entró en el promedio de un finiquito aprobado, se avisa con los nombres.
8. **Lo que quedó fuera se ve.** Una planilla aprobada dice quién trabajó ese periodo y no está. El cierre de mes avisa (sin frenar) de planillas sin aprobar, aguinaldo faltante y finiquitos en borrador; en la gestión, lo mismo impide enviar a revisión. Sin trabajadores registrados no aparece nada.

**Anticipos.** El que se dio en Cuentas (`1120302`) se descuenta eligiendo la deuda: al aprobar, el asiento baja ese anticipo.

**Fecha del asiento:** el último día del mes, u hoy si el mes todavía no terminó (los sueldos de diciembre se pagan antes del 31).

## Aguinaldo y finiquito (PLA-04)

| Rubro | Cálculo | Origen |
|---|---|---|
| Promedio | Total ganado de los 3 últimos meses aprobados ÷ 3 | Formulario enviado |
| Aguinaldo | Promedio ÷ 360 × días del año trabajados (año de 360 días). Desde 3 meses de trabajo | Formulario y norma vigente |
| Indemnización | Promedio × años + promedio ÷ 12 × meses + promedio ÷ 360 × días. Desde más de 90 días | Formulario y norma vigente |
| Desahucio | Promedio × 3, solo en retiro forzoso | Formulario |
| Vacación | Promedio × meses + promedio ÷ 30 × días pendientes, que escribe la contadora | Formulario |
| Otros y deducciones | Los escribe la contadora con su detalle | Formulario |

Los mínimos y el número de meses del desahucio son parámetros con vigencia, no valores en el código: `AGUINALDO_DIAS` (90), `INDEMNIZACION_DIAS` (90) y `DESAHUCIO_MESES` (3). La contadora los carga en la pantalla de PLA-01; sin ellos el sistema avisa y no deja aprobar.

**Aguinaldo:** es una planilla más, en diciembre, con su propia boleta. Entra quien sigue trabajando después del 31 de diciembre; el de quien se retira antes va en su finiquito. Si la persona ya cobró el aguinaldo del año en la planilla, el finiquito no lo repite.

**Nunca dos aguinaldos ni ninguno:** la planilla no paga a quien ya lo cobró en su finiquito del mismo año, y no se anula la planilla de aguinaldos de la que depende un finiquito aprobado: primero se anula el finiquito.

**Avisos que no frenan:** el promedio no usa el último mes completo; se escribieron más días que los que dan las fechas; ya se pagaron días de sueldo o de aguinaldo posteriores al retiro. La diferencia no se descuenta sola: la decide la contadora. También se avisa si no hay planilla aprobada del mes del retiro con esa persona.

**Mínimo de la indemnización:** los 90 días se cuentan en días de calendario; el importe, en años de 360 días y meses de 30.

**Finiquito:** sale en hoja carta, con los rubros en el orden del formulario del Ministerio. La declaración que firma el trabajador solo dice que recibe el importe: no renuncia a nada. Si el Ministerio exige su texto exacto, hay que pasarlo. El sueldo de los días del mes del retiro va en la planilla de ese mes.

**El sistema empieza en 0:** hasta tener tres planillas aprobadas, la contadora escribe el promedio con su motivo. La pantalla dice de qué meses salió cada cifra. Se aprueba antes de imprimir, y al aprobar queda la deuda por pagar.

## Decisiones

- **Una sola deuda por trabajador y mes**, reutilizando Cuentas: sin módulo de pagos propio.
- **El líquido por pagar sí se ve en el libro diario y en Cuentas**, que también leen el delegado y los fiscalizadores: así funciona ya cualquier deuda con nombre. El detalle (haber, descuentos, boleta) solo lo ven Contabilidad y Administración. **Límite conocido:** el asiento lleva una línea por cuenta, así que en una planilla de una sola persona, o en un finiquito con desahucio, quien lee el libro puede deducir el sueldo. El CTO decidió el 25-dic-2026 no ocultar esos asientos: el delegado y los fiscalizadores los siguen viendo.
- **Fuera:** aportes a la Gestora y a la Caja, RC-IVA, bono de antigüedad, provisión mensual de beneficios y archivos para la Oficina Virtual del Ministerio. Lo que manda es «sin impuestos» (22-dic, posterior al 10-dic).

## Preguntas para la contadora (no frenan)

1. ¿El sindicato aporta a la Gestora y a la Caja de Salud por sus trabajadores? Hoy no se calcula.
2. ¿De qué fondo salen los sueldos? Se elige en Configuración; se propone Administración.
3. Los formularios de finiquito que llegaron calculan el desahucio con 3 meses. ¿Se mantiene?

## Cuentas que se eligen en Configuración

Sueldos (`6110101`), sueldos por pagar (`2130101`), aguinaldos, indemnización, desahucio, vacación y beneficios por pagar (`2130102`). En el plan modelo `6110103`, `6110105`, `2130103` y `2130105` están apagadas: hay que activarlas o elegir otra.

## Cómo quedó (27-dic-2026)

| Parte | Migración | Prueba |
|---|---|---|
| Trabajadores, contratos, conceptos y parámetros (PLA-01) | `20270209100000` | 214 |
| Planilla mensual y de aguinaldo, asiento, boletas, Excel (PLA-02 a 04) | `20270209200000` | 189 |
| Finiquito (PLA-04) | `20270209300000` | 190 |
| Gestión completa (QA-04) | — | 192 |

**Tablas:** `app.trabajador` (un renglón por periodo de trabajo), `app.trabajador_contrato` (`desde`, `cargo`, `haber_basico`), `app.planilla_concepto` y `app.parametro_laboral` (`codigo`, `desde`, `valor`). El porcentaje de un concepto es el parámetro que lleva su mismo código.

**Lo que cambió respecto de PR #140:**
- Quien se retiró puede volver a entrar; dos periodos de una persona no se cruzan.
- Guardar sin fecha de retiro no la borra: quitarla se pide aparte.
- Cambiar cargo o haber crea un contrato con fecha; el anterior queda.
- Corregir el ingreso mueve también el primer contrato.
- Con un finiquito aprobado no se cambian las fechas de ingreso ni de retiro.
- El concepto ya no guarda un valor propio y no pasa de sumar a descontar.
- El parámetro no lleva fecha de fin ni moneda: rige hasta el siguiente. Solo se aceptan `SMN`, `AGUINALDO_DIAS`, `INDEMNIZACION_DIAS`, `DESAHUCIO_MESES` y los conceptos en porcentaje.
- Personas jurídicas, no. Nada anterior a 2027 en retiros, parámetros ni planillas; la fecha de ingreso sí puede ser anterior, porque cuenta para la antigüedad.

**Pantallas:** Contabilidad › Planillas › Trabajadores (alta, cambio de cargo y haber, fechas) y Configuración › Planillas (conceptos, parámetros, cuentas y encabezado de la boleta). Solo Contabilidad y Administración.

**El sistema no trae ningún concepto, porcentaje ni parámetro:** los carga la contadora.

**Límites conocidos:** no se borra un contrato ni un valor mal fechado; se corrige su importe en la misma fecha. No hay guion de concurrencia propio de planillas: se serializan con un candado por sindicato.

## Verificación

- Cambiar un haber o un parámetro no altera un mes aprobado.
- Un trabajador no está dos veces en el mismo mes; quien entra a mitad cobra sus días.
- El asiento cuadra; la suma de deudas es el líquido; pagar no crea gasto; anular con pagos se rechaza.
- Los otros cuatro roles no leen ni registran.
- Boleta en media hoja carta; planilla en Excel e impresa.

## Pagar desde Planillas (28-dic, punto 23)

Pedido del CTO: «imprimir boletas; pagar desde Planillas e imprimir la boleta, media hoja carta». El formato definitivo de la boleta llegó después: ver «Formato de la boleta». Sin migración.

- **Quién:** paga Contabilidad, como en Cuentas. Administración ve la planilla y las boletas, sin botones de pago.
- **Un solo camino de pago:** la acción, la RPC, la validación y la clave guardada son los de la ficha de Cuentas (`src/app/(app)/contabilidad/planillas/pago.tsx`, `src/lib/planilla-pago.ts`). Un envío sin respuesta se recupera en cualquiera de las dos pantallas. La retención y la nueva fecha del saldo siguen en Cuentas: un envío guardado allí con retención, fecha, nombre o glosa no se manda desde Planillas (se avisa, con enlace, y solo se puede descartar si no se guardó).
- **Por persona:** caja general o banco general (con número de cheque o transferencia), importe propuesto igual al saldo; admite una parte.
- **Pagar a todos:** una sola caja o banco, con confirmación en la pantalla. Un pago y un recibo de egreso por persona, uno detrás de otro; lo que falla se dice con nombre y motivo, y lo que entró queda. Con banco hay un número para todos y, si hace falta, uno propio por persona (cheques). Avisa si la caja no alcanza. Tras un rechazo se releen los saldos (salvo si venció la sesión: se perdería el resumen). Una parte recuperada dice cuánto queda y no entra en las boletas pagadas. Los recibos se imprimen en grupos de 60.
- **Después:** recibo y boleta de la persona, o todos los de la tanda.
- **Finiquito:** el mismo pago por persona, con su recibo.
- **Boleta:** siempre media hoja carta, dos por hoja, sin mirar el papel del puesto. Usa letra chica según los renglones y los datos que se parten en dos (`boletaDensa`; con letra normal entran 7 renglones); probado con 5, 6, 7, 8 y 21 renglones. Si aun así no cabe (nombres de concepto muy largos o muchos porcentajes), crece y ocupa más de media hoja, sin cortarse.

Recorrido en una pila local con datos ficticios (28-dic): pago total y parcial, caja sin saldo, banco, respuesta perdida (una persona y en la tanda), recarga con un envío pendiente, finiquito, roles ADM y AUX, 390 y 1366 px, y los PDF de 1, 3 y 4 boletas. Cada pago quedó una sola vez.

## Formato de la boleta (30-dic)

Se rehízo con la foto de la boleta de aguinaldo del sindicato (hoja de cálculo impresa). La foto tiene datos de una persona: no está en el repositorio. Sin migración: `src/app/(app)/contabilidad/planillas/[id]/boletas.tsx` y `.bol-*` en `globals.css`.

- **Orden:** nombre del sindicato y líneas del encabezado, con el emblema a la derecha; «BOLETA DE PAGO» con mes y año (mensual) o «BOLETA DE PAGO AGUINALDO» con el año; «(Expresado en bolivianos)»; datos en dos columnas; franjas crema de Ingresos y Descuentos; totales; líquido pagable con el monto en letras terminado en «Bolivianos.»; firmas del trabajador y de Contabilidad.
- **Importes** como en la foto (1,500.00), solo en esta boleta. El resto del sistema sigue con 1.500,00.
- **«Otros descuentos 0.00»** sale cuando no hay ningún descuento.
- **Encabezado:** son las líneas de Configuración, Planillas. Vacío, no sale ninguna. En producción hay que cargar las dos del emblema: «FUNDADO EL 26 DE ENERO DE 1988» y «PERSONERÍA JURÍDICA Nº 9/88» (CTO, 31-dic).
- **Sueldo:** el haber básico vigente; en el aguinaldo, el promedio. **Haber básico:** lo ganado por ese concepto en la planilla (prorrateado por días, o el aguinaldo).
- **Mes** del aguinaldo: el de la planilla (diciembre). La foto dice noviembre; vale el del sistema (CTO, 31-dic).
- **Emblema:** `emblema-tiquipaya.webp`, el de los demás documentos. Dice «fundado el 26 de enero de 1988» y la foto, «16 de enero de 1955»: vale el emblema (CTO, 31-dic).
- **Probado** con datos ficticios en la base local: PDF de 1, 2, 3 y 4 personas (mensual y aguinaldo), 5, 6, 7, 8 y 21 renglones, nombres y conceptos largos y encabezado de 2 y 4 líneas; cada boleta mide 395 pt y caben dos por hoja.
