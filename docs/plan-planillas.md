# Planillas, aguinaldo y finiquito (PLA-02, PLA-03 y PLA-04)

Trabajadores, conceptos y parámetros con vigencia los construye Anett (PLA-01, SIS-88, migración `20270205300000`). Esto se apoya en sus tablas con los nombres acordados en SIS-88.

## Qué pidió cada quien

- **Contadora (17-dic) y CEO (22-dic):** planilla básica, **sin impuestos** ni bono de antigüedad. Boleta de pago con el formato enviado, en rollo de 80 mm y en carta. El aguinaldo usa la misma boleta. El finiquito toma la planilla del mes y las del año, en el formulario del Ministerio de Trabajo.
- **CEO (10-dic, DEC-09):** ningún porcentaje ni monto en el código; un cambio de parámetros no altera meses aprobados; aprobar genera la obligación; pagar después no repite el gasto.
- Solo Contabilidad y Administración ven y registran, controlado en la base.

## Planilla mensual (PLA-02 y PLA-03)

1. Se abre la planilla de un mes. Entran quienes trabajaron algún día de ese mes.
2. Por trabajador: días (30 por mes completo; el sistema propone los que salen de la fecha de ingreso o retiro), más ingresos y descuentos por concepto.
3. **Haber del mes = haber básico vigente ÷ 30 × días.** Un concepto en porcentaje se calcula sobre el haber del mes si suma, y sobre el total ganado si descuenta.
4. Los errores se muestran en la fila: sin haber, sin parámetro, descuentos mayores que lo ganado. Con un error no se aprueba. Un haber menor al salario mínimo o un haber que cambió a mitad de mes son avisos: no frenan.
5. **Aprobar** congela los datos usados (haber, días, porcentajes, importes, cargo) y registra un solo asiento: gasto por fondo contra **una deuda por pagar por trabajador** (`2130101`), más lo retenido.
6. **El pago** se hace en Cuentas, como cualquier deuda: baja la deuda y la caja, sin otro gasto. La planilla muestra cuánto falta pagar.
7. **Anular** con motivo revierte el asiento. Si ya hay pagos, primero se anulan los pagos.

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

**Avisos que no frenan:** el promedio no usa el último mes completo; se escribieron más días que los que dan las fechas; ya se pagaron días de sueldo o de aguinaldo posteriores al retiro. La diferencia no se descuenta sola: la decide la contadora.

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

## Entrega

| Parte | Migración | Prueba |
|---|---|---|
| Planilla mensual y de aguinaldo, asiento, boletas, Excel | `20270206700000` | 189 |
| Finiquito | `20270206800000` | 190 |

No se puede unir antes que PLA-01.

## Verificación

- Cambiar un haber o un parámetro no altera un mes aprobado.
- Un trabajador no está dos veces en el mismo mes; quien entra a mitad cobra sus días.
- El asiento cuadra; la suma de deudas es el líquido; pagar no crea gasto; anular con pagos se rechaza.
- Los otros cuatro roles no leen ni registran.
- Boleta en rollo y en carta; planilla en Excel e impresa.
