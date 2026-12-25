# Ajuste por tipo de cambio y dólares en custodia (FX-02, FX-03)

**Estado:** construido el 24-dic-2026. Migración `20270206500000_ajuste_cambio`, prueba 187. Origen: [lineamiento de caja en dólares y custodia](fuentes/lineamiento-caja-me-custodia-v1.md) y [respuestas de la contadora del 22-dic](fuentes/respuestas-contadora-2026-12-22.md).

## Cómo se usa

1. **Una vez:** en Configuración, «Traspasos y ahorro en dólares», elegir las cuentas:
   - al cambiar dólares por bolivianos: ganancia `4210201`, pérdida `6310201`;
   - del ajuste de cierre: ganancia `4210202`, pérdida `6310202`, y su fondo.
2. **Al terminar un mes o el año:** registrar la tasa de ese día en «Tipo de cambio».
3. En «Contabilidad», «Ajuste por tipo de cambio», elegir la fecha, revisar las diferencias y registrar. El sistema calcula; el asiento sale solo cuando Contabilidad lo registra.

**Custodia:** es otra caja de ingresos en dólares, con su propia cuenta y sin banco de destino. Se crea en Configuración, «Cajas». Los dólares se mueven con un traspaso. **Al crearla hay que asignar a cada persona que cobra la caja operativa en dólares** (Configuración, «Cajas»): con dos cajas, el sistema no elige por su cuenta.

## Reglas

- **Los dólares no cambian.** Cambia lo que valen en bolivianos: cajas, bancos, custodia, deudas por cobrar y por pagar y ahorro, por socio, fondo y deuda.
- **Ganancia y pérdida van separadas.** Si el dólar sube, la caja de ahorro da ganancia y lo que se debe a los socios, pérdida por el mismo importe.
- **Pasar dólares entre cajas o bancos propios no da ganancia ni pérdida:** salen y entran por lo que valen en los libros. El recibo conserva la tasa del día.
- **Cambiar dólares por bolivianos** sí la da: la diferencia frente a la tasa del día, en su cuenta de ganancia o de pérdida.
- **Fecha:** el último día de un mes ya terminado, con el mes abierto y su tasa registrada. El del último día del año entra como ajuste de cierre en el balance ajustado.
- **Se puede repetir:** compara contra lo que dicen los libros, así que solo trae lo que falta.
- **Orden:** no se registra una fecha anterior a un ajuste vigente. Primero se anula el más reciente.
- **Una deuda cobrada, pagada o cambiada de cuenta después de la fecha** no se ajusta: el sistema dice cuál es y qué hacer. Una anulada después se deja fuera y no frena.
- **Se anula con motivo** mientras el mes esté abierto. La tasa usada no se corrige sin anular antes.
- **Flujo de efectivo:** el ajuste del efectivo va aparte, como diferencia de cambio. **Conciliación:** no cuenta como diferencia.

## Cobrar en dólares en «Otros ingresos»

Migración `20270206600000_ingresos_dolares`, prueba 188. Es el primer paso del ejemplo del lineamiento: el pago en dólares por el ingreso de una línea.

- Solo en conceptos **sin precio fijo**: las tarifas están en bolivianos. Esos conceptos son de Contabilidad y administración, no de la auxiliar.
- **«Venta de línea» (10013) e «Ingreso de línea nueva» (10020)** se cargan sin precio fijo si se van a cobrar en dólares. Con precio en bolivianos solo se cobran en bolivianos. Lo decide la contadora.
- Una garantía o dinero de otra persona en dólares no entra por aquí: se registra en Cuentas, como deuda por pagar en dólares, para que el ajuste por tipo de cambio la siga.
- El dinero entra a la caja de ingresos en dólares. El ingreso va en bolivianos a la tasa del día; sin esa tasa no se cobra.
- El recibo dice USD, el tipo de cambio y el monto en letras en USD. Vale igual para ahorro, deudas, bancos y egresos en dólares, que antes no se podían imprimir. **La migración va antes del primer cobro en dólares:** sin ella, el recibo saldría en Bs.

## Límites

- Vender dólares o pagar con ellos usa la tasa del día. Si se compraron a otra, queda un resto en bolivianos que recoge el siguiente ajuste.
- El pase entre cajas propias va al valor medio de los libros. Los restos en bolivianos viajan con el pase; si la media se aleja más de la mitad de la tasa del día, se usa la tasa del día. El siguiente ajuste lo deja exacto.
- La ganancia y la pérdida de las cajas y bancos propios se compensan entre sí. Las de deudas y ahorro van brutas.
- Una deuda en dólares que se cobró, pagó o cambió de cuenta entre la fecha del ajuste y el día en que se registra frena el ajuste: hay que anular ese movimiento y volver a registrarlo. **Conviene registrar el ajuste antes de cobrar deudas en dólares del mes nuevo.**
- Una deuda ya ajustada no se anula sin anular antes el ajuste, y el ajuste no se anula si después se cobró la deuda. El aviso dice qué anular.
- Si cambió el plan de cuentas, primero se pasan los saldos. Un ajuste anterior al cambio deja bolivianos en el plan viejo, que se pasan después.
- El informe a las bases muestra del ajuste solo lo que cambió el efectivo.
- Los dólares **de terceros** no van en la caja de custodia: son otra cuenta (`1110108`) con su deuda (`2140106`).
- Los egresos se siguen pagando solo en bolivianos. Para gastar dólares, primero se cambian con un traspaso.

## Falta

- Que la contadora confirme si el ajuste se hace cada mes o solo al cierre del año. El sistema admite las dos formas.
- Aplicar la migración en producción.
