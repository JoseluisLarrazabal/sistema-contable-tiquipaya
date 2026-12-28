# Lógica contable del sistema SMTT

Para la contadora y la dirección del sindicato · 23 de diciembre de 2026, corregido el 24 con las observaciones de la dirección y las respuestas de la contadora · estado de lo construido al 25

Copia del documento compartido: <https://claude.ai/artifact/PGooi9nkRCMJPaYMLAiGMA>. Si difieren, vale el documento compartido.

## Lo esencial

Casi todos los asientos se hacen solos. Quien cobra o paga registra el recibo; el sistema arma el asiento con su Debe y su Haber, lo numera y lo lleva al Libro Diario y al Libro Mayor en el mismo momento.

- **Partida doble siempre.** Si el Debe y el Haber no son iguales, el asiento no se guarda.
- **Nada se borra ni se modifica.** Un error se corrige con un asiento inverso o con un ajuste controlado, con motivo, fecha y usuario.
- **Un solo registro alimenta todo:** Libro Diario, Libro Mayor, Sumas y Saldos, los cinco estados financieros y el informe económico bimestral a las bases. Ninguno se llena aparte.
- **El asiento manual queda para lo que no tiene recibo:** depreciación, provisiones, devengamientos y reclasificaciones. Admite de 2 a 100 líneas.
- **Un mes con operaciones sin asiento no se puede cerrar.**

Los códigos de cuenta de este informe son los del plan modelo V1.1. Ese plan se cargó en el sistema el 25 de diciembre. Los importes son ejemplos.

## Bases contables

### Plan de cuentas

Tiene cinco niveles y solo reciben movimientos las cuentas del último nivel.

| Clase | Contenido | Naturaleza |
| --- | --- | --- |
| 1 Activo | Disponibilidades, derechos de cobro, inventarios, bienes de uso | Deudora |
| 2 Pasivo | Proveedores, préstamos, obligaciones laborales y fiscales, ahorros y garantías, ingresos anticipados | Acreedora |
| 3 Patrimonio | Patrimonio institucional, reservas, resultados acumulados, resultado de la gestión | Acreedora |
| 4 Ingresos | Operativos, aportes y multas, alquileres, materiales, financieros, otros | Acreedora |
| 5 Costos | Costo de materiales vendidos, costos directos | Deudora |
| 6 Gastos | Operativos, depreciaciones, financieros, ajustes y pérdidas | Deudora |

Las cuentas que restan llevan la naturaleza contraria a su clase. Ejemplo: `1240106` Depreciación acumulada de equipos de computación es de activo y acreedora.

### Qué guarda cada línea del asiento

- **Cuenta** y **Debe o Haber**, nunca los dos en la misma línea.
- **Fondo:** para qué es el dinero. Son seis: Administración, Pro-Canastón, Pro-Deporte, Pro-Festividad, FAS y Bolsa Común. Acompaña a las cuentas de ingreso y de gasto.
- **Persona:** obligatoria en las cuentas con auxiliar, como ahorros, préstamos, garantías y sueldos. En este sistema, **subcuenta y cuenta auxiliar son lo mismo**: la parte de una cuenta que pertenece a un socio, a su vehículo o a un proveedor.
- **Dólares y tipo de cambio**, si la cuenta es en moneda extranjera.

La cuenta dice qué es el movimiento; el fondo, a qué se destina. Contabilidad decide en una sola pantalla a qué fondo va cada concepto y desde qué fecha; lo ya registrado conserva el suyo. Una hoja de ruta es un solo ingreso (`4110101`) repartido en cinco fondos.

### Cuándo se reconoce

El principio es el devengado. En la práctica hay que distinguir dos casos:

- **Hojas, frecuencias y otros cobros de ventanilla:** el ingreso se registra el día en que se cobra y se emite el recibo. Una semana sin pagar aparece en el kardex como faltante, pero **durante el año no genera una cuenta por cobrar en el libro**. Al terminar la gestión, la contadora registra lo que quedó debiendo cada vehículo.
- **Deudas, compras a crédito, multas y alquileres registrados en Cuentas:** se reconocen al nacer la obligación, aunque no haya movimiento de dinero.

Una hoja de 2027 cobrada entre el 28 y el 31 de diciembre de 2026 es ingreso de 2026 y semana de 2027 en el kardex.

### Moneda

Los libros se llevan en bolivianos. Una cuenta en dólares guarda además los dólares y el tipo de cambio registrado para esa fecha. Hay una sola tasa contable por día; sin ella, la operación en dólares se rechaza.

### Numeración

Los asientos llevan la serie `AS`, y cada comprobante la suya. Todas empiezan en 1 cada 1 de enero, según la fecha del documento. El número del asiento sigue el orden de registro; el Libro Diario los ordena por fecha y después por número.

| Serie | Documento |
| --- | --- |
| `HR` | Hojas de ruta y nivelaciones |
| `AH` | Ahorro de socios |
| `MV` | Frecuencias, trámites, compra y venta de materiales |
| `IN` | Otros ingresos |
| `EG` | Egresos |
| `TR` | Traspasos y pase a banco |
| `RC` | Cobros de deudas y préstamos recibidos |
| `AS` | Asientos contables |

Los códigos de deuda (`CXC` y `CXP`) no se reinician: identifican una deuda que puede durar varios años.

## Cómo nace un asiento

Hay dos caminos: el automático, que sale de un recibo, y el manual, que escribe la contadora. Los dos terminan en el mismo libro.

1. **Recibo o movimiento:** cobro, egreso, ahorro, traspaso, deuda, material o cierre del día.
2. **Regla del concepto:** pone las cuentas del Debe y del Haber, y reparte por fondo.
3. **Control automático:** Debe igual a Haber, mes abierto, cuenta activa, caja igual al Mayor.
4. **Asiento numerado** (serie `AS`), que va al Diario, al Mayor y a Sumas y Saldos.

Cada concepto tiene una regla contable con sus cuentas, definida por la contadora en Configuración. Al cobrar o pagar se aplica la regla vigente en esa fecha; cambiarla después no altera lo ya registrado.

Si a la regla le falta algo, el recibo se emite igual para no frenar la ventanilla. La operación queda **pendiente de asiento** con su motivo, y se contabiliza desde la misma pantalla de libros. Las deudas son la excepción: si no se pueden contabilizar, no se guardan.

## Asientos automáticos por apartado

Estos son los apartados que generan asiento sin que nadie escriba cuentas. «Caja» es siempre la caja de quien cobra; cada una tiene su propia cuenta.

| Caja | Ingresos | Ahorro de socios |
| --- | --- | --- |
| Contadora | `1110101` | `1110103` |
| Auxiliar | `1110102` | `1110104` |
| Delegado | `1110110` | No tiene |
| Secretaria de ahorro | No tiene | `1110105` |

### Cobros en ventanilla

| Operación | Debe | Haber | Fondo |
| --- | --- | --- | --- |
| Hoja de ruta, Bs 90 | Caja 90 | `4110101` Venta de hojas 90 | Administración 57, Pro-Canastón 18, Pro-Deporte 3, Pro-Festividad 6, FAS 6 |
| Nivelación, Bs 90 por semana | Caja 90 | `4110102` Nivelación de hojas 90 | El mismo reparto |
| Frecuencia de radiomóvil, Bs 54 | Caja 54 | `4110201` Frecuencia radiomóvil 54 | Bolsa Común |
| Frecuencia de camioneta, Bs 70 | Caja 70 | `4110202` Frecuencia camionetas 70 | Bolsa Común |
| Frecuencia anual de volqueta, Bs 2.000 | Caja 2.000 | `4110203` Frecuencia volquetas 2.000 | Bolsa Común |
| Cuota sindical, Bs 60 | Caja 60 | `4120101` Cuota sindical 60 | Administración |
| Pro-Canastón, Bs 140 | Caja 140 | `4120103` o `4120104` 140 | Pro-Canastón |
| Afiliaciones, trámites, alquileres y multas cobrados al contado | Caja | La cuenta de ingreso del concepto | El del concepto, casi siempre Bolsa Común |
| Garantía de alquiler recibida, Bs 1.000 | Caja 1.000 | `2140103` Garantías recibidas 1.000 | No corresponde: no es un ingreso |

La garantía de alquiler **no es un ingreso: es una deuda por devolver**. Por eso va al pasivo y no se reparte a ningún fondo.

El socio recibe un solo recibo por cobro, con una línea por cada cosa que pagó. En el libro, cada línea conserva su número y su asiento, y se puede anular por separado. El ahorro sale en su propio recibo, con un asiento de pasivo.

### Ahorro de socios

El ahorro es dinero del socio, no ingreso del sindicato. Va a una caja separada y cada línea lleva el nombre del socio.

| Operación | Debe | Haber |
| --- | --- | --- |
| Ahorro recibido, Bs 10 | Caja de ahorro 10 | `2140101` Ahorros por devolver 10 |
| Depósito del ahorro en el banco | `1110302` Banco de ahorros | Caja de ahorro |
| Retiro del banco para la caja de ahorro | Caja de ahorro | `1110302` Banco de ahorros |
| Devolución al socio | `2140101` Ahorros por devolver | Caja de ahorro |

Al cerrar el día, el ahorro contado y con su arqueo cerrado pasa solo al banco de ahorros, con la glosa que escriba la contadora. Si no se cuenta, se queda en la caja y no frena el cierre. También se puede depositar con un traspaso.

La devolución baja lo que se debe al socio: no es un gasto. No genera interés ni descuenta deudas, y el sistema no deja devolver más de lo ahorrado. La ordinaria se hace en las fechas de la campaña; la anticipada, solo por venta de la línea o emergencia de salud, la registra la contadora con la carta del socio.

### Egresos

| Operación | Debe | Haber |
| --- | --- | --- |
| Gasto pagado (luz, refrigerio, honorarios) | La cuenta de gasto del concepto | Caja |
| Compra de un bien de uso | `1230801` u otra de activo fijo | Caja |
| Insumos y abarrotes del Canastón | `1130201` Insumos para Canastón | Caja |

El egreso pide beneficiario, glosa y respaldo. No se elige fondo: es el del concepto. No se puede registrar si deja la caja en negativo. La contadora también puede pagar desde el banco, con el número del cheque o de la transferencia.

### Garantías de alquiler

Se registran en Cuentas, a nombre de quien alquila. El sistema dice qué garantías siguen abiertas y no deja devolver más de lo recibido ni dos veces.

| Operación | Debe | Haber |
| --- | --- | --- |
| Se recibe la garantía | Caja 1.000 | `2140103` Garantías recibidas 1.000 |
| Se devuelve completa | `2140103` Garantías recibidas 1.000 | Caja 1.000 |

Si se retiene una parte por daños, sale un solo asiento con tres cuentas. Ejemplo: se devuelven 800 y se retienen 200.

| Cuenta | Debe | Haber |
| --- | --: | --: |
| `2140103` Garantías recibidas | 1.000 |  |
| Caja |  | 800 |
| Cuenta de ingreso que elija la contadora |  | 200 |
| **Total** | **1.000** | **1.000** |

Solo lo retenido es ingreso, y lleva fondo y motivo.

### Traspasos y bancos

| Operación | Debe | Haber |
| --- | --- | --- |
| Depósito al banco | `1110301` Bancos | Caja |
| Retiro del banco | Caja | `1110301` Bancos |
| La auxiliar entrega efectivo a la contadora | `1110101` Caja de la contadora | `1110102` Caja de la auxiliar |
| Compra de dólares con bolivianos | Caja en dólares | Caja en bolivianos |
| Comisión que cobra el banco | Gasto por comisión bancaria | `1110301` Bancos |
| Interés que abona el banco | `1110301` Bancos | `4210101` Intereses bancarios |

Los traspasos no son ingreso ni gasto. La comisión y el interés sí, y entran con la fecha del extracto. En el cambio de moneda, la diferencia contra la tasa contable del día va a diferencia de cambio.

### Traspasos entre fondos

El dinero sigue en la misma caja o banco: solo cambia el fondo al que pertenece. Lo registra la contadora y sale una constancia que firman el responsable de caja y el delegado.

| Operación | Debe | Haber |
| --- | --- | --- |
| De Administración a Bolsa Común, Bs 100 | Cuenta elegida, fondo Administración 100 | Cuenta elegida, fondo Bolsa Común 100 |

Antes del primero, la contadora elige la cuenta. Va la misma en los dos lados, así que los ingresos y gastos del sindicato no cambian.

### Cuentas por cobrar y por pagar

Cada deuda tiene su código, su persona, sus cuotas y su saldo. Ese saldo es el del Mayor.

| Operación | Debe | Haber |
| --- | --- | --- |
| Préstamo entregado a un socio | `1120602` Préstamos a afiliados | Caja |
| Fondo entregado con cargo a rendir | `1120303` Fondos a rendir | Caja |
| Rendición de ese fondo | Gastos, con su fondo | `1120303` Fondos a rendir |
| Devolución de lo que sobró | Caja | `1120303` Fondos a rendir |
| Multa, cuota o alquiler reconocido sin cobrar | `1120101` Cuentas por cobrar socios | Ingreso |
| Cobro de esa deuda | Caja | `1120101` Cuentas por cobrar socios |
| Compra o servicio a crédito | Gasto o activo | `2110101` Proveedores |
| Sueldo devengado | `6110101` Sueldos | `2130101` Sueldos por pagar |
| Préstamo recibido | Caja | `2120101` Préstamos por pagar |
| Pago de una deuda | La cuenta por pagar | Caja |

Cobrar una deuda no es un ingreso nuevo y pagarla no es un gasto nuevo. En los casos sin efectivo, la contadora elige la contrapartida y el sistema arma el asiento. Los intereses se registran aparte: no bajan el capital. Una deuda cargada en otra cuenta o a otra persona se corrige pasando su saldo, sin rehacerla. Las deudas se cobran y se pagan desde una caja, no directo desde el banco: para usar dinero del banco se registra antes el retiro.

### Deuda de hojas al terminar la gestión

La contadora la registra desde Cuentas, con la lista de lo que quedó debiendo cada vehículo. No se hace con el asiento manual: sin el enlace con el socio y la gestión, el pago posterior entraría otra vez como ingreso. Ejemplo: 3 semanas a Bs 90.

| Operación | Debe | Haber |
| --- | --- | --- |
| Reconocer la deuda | `1120103` Nivelaciones por cobrar 270 | `4110102` Nivelación de hojas 270, con el mismo reparto por fondo |
| Reconocer la frecuencia anual de una volqueta | `1120104` 2.000 | `4110203` Frecuencia volquetas 2.000 |
| Cobrarla después, en ventanilla o en Cuentas | Caja 270 | `1120103` 270 |

- **Fecha:** dentro de la gestión que termina; el 31 de diciembre si no se cambia. Para 2026 se puede registrar desde el 28 de diciembre.
- **Pagos en partes:** solo en Cuentas. La ventanilla cobra el saldo completo.
- **Multas, cuota sindical y Pro-Canastón** no entran en esta deuda: tienen su propio concepto.

### Cobros con talonario durante un corte

Si se cae internet, la ventanilla cobra con un talonario numerado. Después la contadora registra cada papel con su fecha y con la caja de quien cobró. El asiento es el mismo de un cobro normal, fechado el día del papel. Ese día tiene que seguir abierto.

### Materiales: panters, letreros y logotipos

| Operación | Debe | Haber |
| --- | --- | --- |
| Compra al contado, 10 a Bs 60 | `1130101` Inventario 600 | Caja 600 |
| Compra a crédito, 10 a Bs 60 | `1130101` Inventario 600 | `2110101` Proveedores 600 |
| Venta de 2 a Bs 80: ingreso | Caja 160 | `4140101` Venta de panters 160 |
| La misma venta: costo | `5110101` Costo de venta 120 | `1130101` Inventario 120 |
| Existencia inicial | `1130101` Inventario | La cuenta que elija la contadora |
| Conteo con faltante o daño | Cuenta de gasto por faltantes | `1130101` Inventario |
| Conteo con sobrante | `1130101` Inventario | Cuenta de ingreso por sobrantes |
| Ajuste de valor, si baja | Cuenta de gasto | `1130101` Inventario |
| Ajuste de valor, si sube | `1130101` Inventario | Cuenta de ingreso |

La venta genera un solo asiento de cuatro líneas. El costo sale por **promedio ponderado móvil** y nadie lo escribe. No se vende lo que no hay en existencia. En el conteo la contadora escribe cuántas unidades hay y el sistema calcula la diferencia.

### Arqueo y cierre del día

| Operación | Debe | Haber | Fecha |
| --- | --- | --- | --- |
| Faltante de caja, Bs 20 | `6410101` Faltantes 20 | Caja 20 | El día que se cierra |
| Sobrante de caja, Bs 20 | Caja 20 | `4310103` Sobrantes 20 | El día que se cierra |
| Pase automático al banco | `1110301` Bancos | Cada caja general | El siguiente día hábil, como primer asiento |

El ajuste por faltante o sobrante sale del conteo: su importe no se escribe. El pase al banco es el único asiento que el sistema crea sin que nadie registre una operación; lo dispara el cierre del día.

**Feriados.** El pase salta sábados, domingos y los feriados cargados en Configuración. Los de 2027 ya están.

**Fuerza mayor.** Si el banco no atiende por un paro u otro motivo, la contadora usa «Cambiar la fecha del pase»: elige la fecha real y escribe el motivo. El sistema anula el pase con un asiento inverso y registra otro igual con la fecha nueva, enlazados. Mientras tanto el dinero figura en la caja, que es donde está.

### Dólares

Al cobrar en bolivianos una deuda en dólares, la deuda baja por su valor en libros y la diferencia va a resultado. Ejemplo: USD 100 reconocidos a 6,96 y cobrados a 7,50.

| Cuenta | Debe | Haber |
| --- | --: | --: |
| Caja en bolivianos | 750 |  |
| Cuentas por cobrar en dólares |  | 696 |
| `4210201` Diferencia de cambio ganada |  | 54 |

Si la diferencia es en contra, va al Debe de `6310201` Diferencia de cambio perdida.

**Ajuste por tipo de cambio.** Al terminar un mes o el año, el sistema compara lo que los dólares valen en los libros con lo que valen a la tasa de ese día. Contabilidad revisa las diferencias y registra el asiento. La ganancia va a `4210202` y la pérdida a `6310202`, por separado. Los dólares no cambian; cambia su valor en bolivianos.

**Otro precio en un cobro.** «Cobrar» propone el precio normal y quien cobra puede escribir otro solo para ese cobro. El ingreso va por lo cobrado, el reparto entre fondos se ajusta en proporción y la glosa anota los dos precios. El delegado no puede cambiarlo.

**Cobros en dólares.** «Otros ingresos» puede cobrar en dólares los conceptos sin precio fijo. El dinero entra a la caja en dólares, el ingreso va en bolivianos a la tasa del día y el recibo dice USD.

### Saldos de apertura

La contadora sube una planilla con los saldos conciliados. El sistema la revisa entera y la registra contra una cuenta patrimonial puente, `3110101`.

| Saldo | Debe | Haber |
| --- | --- | --- |
| Caja o banco | Caja o banco | `3110101` Patrimonio de apertura |
| Ahorro de un socio | Caja de ahorro | `2140101` Ahorros por devolver |
| Deuda por cobrar | Cuenta por cobrar | `3110101` |
| Deuda por pagar | `3110101` | Cuenta por pagar |
| Otra cuenta de balance | Según su saldo | Según su saldo |

La pantalla muestra cuánto queda por cuadrar. No se admiten saldos en ingresos ni gastos.

### Lo que no genera asiento

Registrar socios y vehículos, cambiar precios, reimprimir un recibo, consultar el kardex, contar una caja que cuadra, verificar los requisitos del Canastón y registrar su entrega.

## Asiento manual

Lo registran la contadora y el superadministrador, en Contabilidad, Asientos manuales. Sirve para todo lo que no nace de un recibo. No imprime comprobante.

**Lleva de 2 a 100 líneas.** Se pueden poner todas las cuentas que haga falta al Debe y al Haber, mientras los totales sean iguales. Ejemplo con seis cuentas, depreciación del año:

| Cuenta | Debe | Haber |
| --- | --: | --: |
| `6210101` Depreciación de edificaciones | 500 |  |
| `6210103` Depreciación de muebles, enseres y equipos de oficina | 120 |  |
| `6210104` Depreciación de equipos de computación | 80 |  |
| `1240101` Depreciación acumulada Edificación Lavadero |  | 500 |
| `1240105` Depreciación acumulada de muebles, enseres y equipos de oficina |  | 120 |
| `1240106` Depreciación acumulada de equipos de computación |  | 80 |
| **Total** | **700** | **700** |

Reglas al registrarlo:

- Fecha de hoy o anterior, en un mes abierto. Puede caer en un día ya cerrado, porque no toca caja ni banco.
- Glosa y respaldo.
- Fondo en las cuentas de ingreso y de gasto; en las demás no se admite.
- Persona en las cuentas con auxiliar.
- En una cuenta en dólares, el tipo de cambio es el registrado para esa fecha.

### Cuentas de movimiento restringido y ajustes contables controlados

**Regla.** Las cuentas vinculadas a módulos operativos no admitirán asientos manuales libres. No obstante, la contadora podrá realizar ajustes, regularizaciones, reclasificaciones, reversiones y registros de saldos iniciales mediante mecanismos controlados que garanticen la consistencia entre la contabilidad general y los registros individuales.

**Excepción (asiento extraordinario).** Por decisión posterior, el asiento manual también admite esas cuentas para casos extraordinarios. La pantalla avisa al elegirlas; el asiento no mueve los registros individuales, y el control de saldos lo señala.

No se limita a la contadora: se limita la inconsistencia. Un asiento libre que baje Bs 500 de «Cuentas por cobrar socios» cuadra en el Mayor, pero no dice qué socio dejó de deber, y en su ficha seguiría debiendo. Con el ajuste, el sistema pide además el socio, la deuda, el artículo o el banco, y cuadran los dos.

| Cuenta | Movimiento normal | Ajustes de la contadora | Dónde |
| --- | --- | --- | --- |
| Cajas | Recibo, egreso, traspaso | Faltantes y sobrantes, saldo inicial, anulación | Arqueo, Saldos de apertura |
| Bancos | Traspaso, pase automático, egreso por cheque o transferencia | Comisiones, intereses, depósitos directos, cambio de fecha del pase | Cajas y arqueo, Banco |
| Por cobrar y por pagar | Alta, cobro o pago de cada deuda | Condonación o castigo, paso a otra cuenta o persona, saldo inicial, anulación | Ficha de la deuda |
| Garantías | Recepción y devolución | Retención por daños, paso a otra cuenta o persona | Ficha de la garantía |
| Ahorro de socios | Depósito y devolución | Paso de un depósito al socio correcto, saldo inicial | Consulta de ahorros |
| Inventario | Compra y venta | Conteo físico con faltante, sobrante o daño; ajuste de valor sin cambiar las unidades; existencia inicial | Materiales, Contar y ajustar |
| Activos fijos | Compra | Depreciación, venta, baja y correcciones | Automático en «Activos fijos», cuando Contabilidad lo registra; lo demás, asiento manual |

Todo ajuste guarda motivo, usuario, fecha y su asiento. Los de deudas e inventario piden además el respaldo. En la pantalla del asiento manual, al elegir una de estas cuentas aparece la alerta «Solo usar esta cuenta en casos extraordinarios; su uso correcto no es en este apartado» y dónde se ajusta.

## Los libros

Los tres libros están en Contabilidad, se imprimen y se bajan a Excel. No se «mayorizan» en un proceso aparte: cada asiento aparece en los tres apenas se registra.

| Libro | Qué muestra | Filtros | Periodo máximo |
| --- | --- | --- | --- |
| **Diario** | Asientos completos por fecha y número, con subtotal por asiento y total general | Periodo, tipo, origen automático o manual, cuenta, fondo, y búsqueda por glosa, placa, socio o comprobante | La gestión completa |
| **Mayor** | Una cuenta: saldo anterior, cada movimiento con saldo corrido y saldo final | Cuenta, periodo, fondo o «sin fondo», persona, vehículo, y búsqueda por glosa, asiento o comprobante | La gestión completa |
| **Sumas y Saldos** | Por cuenta: saldo anterior, sumas del Debe y del Haber, saldo deudor o acreedor, con subtotales por nivel | Periodo, fondo o «sin fondo», nivel (Clase, Grupo, Subgrupo, Familia o Cuenta) | 366 días |

Los tres llevan el mismo encabezado, en este orden: organización, título, gestión, periodo y «Expresado en bolivianos (Bs)». Debajo dice si es el consolidado o una consulta parcial. Impresos y en Excel terminan con dos firmas por cargo, sin nombres: «Elaborado por — Contadora» y «Revisado / autorizado por».

### Libro Diario

Se consulta por mes, trimestre, gestión completa o entre dos fechas. En pantalla se ve de a 100 asientos; en Excel se baja entero, hasta 20.000 asientos por archivo. Con más, se baja por trimestre o por mes.

Cada asiento es de uno de siete tipos: ingreso, egreso, traspaso, ajuste, apertura, cierre y traspaso de plan de cuentas. Así se ve una venta de hoja de ruta:

**Libro Diario · Gestión 2027 · Del 01/01/2027 al 31/01/2027 · Expresado en bolivianos (Bs)**

| Fecha | N.º | Tipo | Comprobante | Código | Cuenta | Glosa | Debe | Haber | Fondo |
| --- | --- | --- | --- | --- | --- | --- | --: | --: | --- |
| 11/01/2027 | 1 | Ingreso | HR-2027-000001 | `1110102` | Caja de la auxiliar | Por concepto de venta de hoja de ruta, semana 2, gestión 2027, placa 1234ABC, según recibo HR-2027-000001 | 90,00 |  |  |
|  |  |  |  | `4110101` | Venta de hojas |  |  | 57,00 | Administración |
|  |  |  |  | `4110101` | Venta de hojas |  |  | 18,00 | Pro-Canastón |
|  |  |  |  | `4110101` | Venta de hojas |  |  | 3,00 | Pro-Deporte |
|  |  |  |  | `4110101` | Venta de hojas |  |  | 6,00 | Pro-Festividad |
|  |  |  |  | `4110101` | Venta de hojas |  |  | 6,00 | FAS |
|  |  |  |  |  | **Subtotal del asiento** |  | **90,00** | **90,00** |  |

La glosa la arma el sistema con lo que ya está registrado y no se puede cambiar después. No lleva el nombre del socio: el nombre está en la línea de su cuenta. En un egreso incluye la glosa que escribió la contadora y el respaldo.

Los asientos se distinguen por el color alterno, una línea y su subtotal, también en blanco y negro. Se puede agrupar los fondos u ocultar esa columna sin cambiar los importes. Al filtrar por una cuenta se ve el asiento entero.

### Libro Mayor

El saldo sigue la naturaleza de la cuenta: en una deudora suma el Debe, en una acreedora suma el Haber. Arriba, una tarjeta dice la cuenta, su naturaleza y cuatro totales: saldo anterior, Debe, Haber y saldo final. Un saldo contrario a su naturaleza sale marcado. El lado del saldo va en su propia columna: D, deudor; A, acreedor. Las líneas de un mismo asiento van juntas, con el mismo fondo de color.

Buscar en el Mayor solo esconde filas: los saldos y los totales siguen siendo los de toda la consulta, y la hoja lo dice. Con un fondo elegido, avisa que no es el saldo total de la cuenta.

También hay Mayor por socio y por vehículo: la suma de los Mayores de todas las personas da el Mayor de la cuenta. Cada subcuenta tiene su código: el de la cuenta, el número de la persona y, en las cuentas de deudas por cobrar, el de su vehículo. Por ejemplo, `1120103-0007` es el total de la persona 7, `1120103-0007-0012` es su vehículo 12 y `1120103-0007-0000`, lo que no corresponde a ningún vehículo. «Subcuentas» muestra el saldo de todas las de una cuenta, con el total por propietario.

### Sumas y Saldos

Es el balance de comprobación. Tiene seis columnas: saldos anteriores, sumas del periodo y saldos finales, cada uno con sus dos lados. Desde cada cuenta se abre su Mayor con el mismo periodo, y desde las que tienen subcuentas, el detalle por persona y vehículo.

- **Un subtotal no compensa.** Si dentro de un grupo una cuenta tiene 100 deudor y otra 40 acreedor, el grupo muestra 100 y 40, no 60. Los subtotales son informativos y no se suman otra vez en el total.
- **Dentro de una cuenta sí hay un solo saldo**, el mismo de su Mayor, aunque unas personas deban y otras tengan a favor. Quién debe y quién tiene a favor se ve en «Subcuentas».
- Los niveles se contraen y se expanden en pantalla; impreso sale todo. Las cuentas sin saldo ni movimientos se ocultan, y se pueden mostrar.
- Al pie, la comprobación: la diferencia de saldos anteriores, de sumas y de saldos finales debe ser 0,00.

### Avisos de los libros

- Si hay operaciones sin asiento en el periodo, la hoja lo dice en pantalla, en papel y en Excel: el libro está incompleto.
- Con filtro de fondo, el Debe y el Haber pueden no coincidir, porque la caja no lleva fondo. La hoja lo aclara.
- Sin filtro, si no coincidieran, sale un aviso de error.

## Auxiliares y conciliación

El Mayor dice cuánto hay en cada cuenta; el auxiliar dice de quién es. La pantalla «Control de saldos» compara los dos a una fecha y nombra el movimiento que causa cada diferencia. Solo muestra: no corrige ni crea asientos.

| Auxiliar | Libro | Detalle contra el que se compara |
| --- | --- | --- |
| Ahorro de socios | Cuenta de ahorros por devolver | Suma por socio |
| Deudas | Cada cuenta por cobrar o por pagar | Suma de los saldos de sus deudas |
| Materiales | Cada cuenta de inventario | Valor de las existencias |
| Cajas y bancos | La cuenta de cada caja | Suma de sus recibos, egresos y traspasos |

Límite: no detecta un importe mal escrito en el propio recibo, porque el error queda igual en los dos lados. Eso lo muestran el arqueo y la «Conciliación bancaria», que es otra pantalla: en el paso 1 se carga el extracto del banco y en el paso 2 se compara con los libros. Ninguna de las dos hace asientos.

## Cierres

### Cierre del día

1. **Precierre.** Se congela el saldo de las cajas. Desde ahí no entran cobros, egresos ni anulaciones con esa fecha.
2. **Arqueo.** Se cuenta cada caja y se compara con el saldo congelado. Firman en papel el responsable de la caja (contadora o auxiliar) y el delegado como supervisor. Para firmar no usa el sistema.
3. **Regularización.** Si hay faltante o sobrante, la contadora registra el ajuste con su motivo.
4. **Cierre definitivo.** El efectivo de las cajas de ingresos pasa al banco general con fecha del siguiente día hábil y la caja empieza en 0,00. La caja de ahorro contada pasa al banco de ahorros, salvo que la contadora la deje en la caja. La glosa de cada pase se puede modificar antes de confirmar.

El día cerrado no se reabre. Antes del cierre definitivo se puede reabrir con motivo. El ahorro no frena el cierre: si su caja no se contó, el dinero se queda en ella.

Ejemplo: saldo según sistema 10.000, contado 9.980, faltante 20.

| Asiento | Fecha | Debe | Haber |
| --- | --- | --- | --- |
| Ajuste de arqueo | El día que se cierra | `6410101` Faltantes 20 | Caja 20 |
| Pase a banco | El siguiente día hábil | `1110301` Bancos 9.980 | Caja 9.980 |

### Cierre del mes

Cada mes pasa de **abierto** a **en revisión** y a **cerrado**. En revisión y cerrado no admite asientos. No se cierra un mes con operaciones sin asiento ni con un día en precierre. Reabrirlo exige un motivo y queda en la bitácora.

### Cierre de la gestión

El orden es: balance de comprobación, asientos de ajuste, balance ajustado, revisión y aprobación de QUIVO, estados financieros emitidos y asiento de cierre. La contadora registra los ajustes y envía la gestión a revisión. Solo se aprueba si el balance, el flujo de efectivo y el patrimonio cuadran. El asiento de cierre lleva ingresos y gastos a `3310101` Excedente o déficit de gestión y de ahí al resultado acumulado. Los demás saldos siguen en la gestión nueva sin otro asiento.

Los estados financieros definitivos llevan al lado las cifras de la gestión anterior, tomadas de la versión que se emitió. Por eso, para aprobar una gestión primero hay que emitir la anterior. En la primera gestión con asientos sale una sola columna.

Hasta que se registra el cierre, el balance muestra el resultado del año en un renglón propio del patrimonio, para que la igualdad se cumpla.

## Anulaciones y correcciones

Anular crea un asiento inverso: las mismas cuentas e importes, con el Debe y el Haber cambiados. El original queda visible y cada uno dice cuál es su par.

| Asiento | Debe | Haber |
| --- | --- | --- |
| Original: material de escritorio, Bs 45 | `6110201` Material de escritorio 45 | Caja 45 |
| Anulación | Caja 45 | `6110201` Material de escritorio 45 |

- La anulación lleva **la fecha del día en que se anula** y su motivo. Si en enero se anula algo de diciembre, diciembre queda igual y la corrección aparece en enero.
- Lo que deba corregirse dentro de diciembre se registra antes de cerrar el mes, con un asiento fechado en diciembre.
- Un asiento se anula una sola vez, y una anulación no se anula.
- Un asiento que nació de un recibo se corrige anulando el recibo. Al registrar el correcto se indica a cuál reemplaza y los dos quedan enlazados.
- No se anula el origen de una deuda que ya tiene pagos, ni una compra cuyas unidades ya se vendieron.
- Anulan la contadora y el superadministrador. La auxiliar, la secretaria y el delegado no.

## Estados financieros y accesos

Los cinco estados se ven a cualquier fecha, en versión **preliminar**, con las cifras del libro. No se exportan ni se imprimen en limpio.

1. **Balance General:** activo y pasivo, corriente y no corriente, y patrimonio. Comprueba que activo sea igual a pasivo más patrimonio.
2. **Estado de Resultados:** ingresos, costos y gastos desde el 1 de enero hasta la fecha elegida.
3. **Flujo de Efectivo:** lo que entró y salió de cajas y bancos por operación, inversión y financiamiento. No cuenta los traspasos propios y comprueba que coincida con el saldo de cajas y bancos.
4. **Cambios en el Patrimonio:** saldo inicial, excedente o déficit, otros movimientos y saldo final, igual al del Balance General.
5. **Notas:** textos por gestión, que escriben la contadora y QUIVO.

En el Flujo de Efectivo, el ahorro de los socios y los préstamos van en financiamiento, y la compra de bienes de uso, en inversión. Esa clasificación la confirma quien firma los estados.

**Avisos:** cuentas sin rubro, saldos contrarios a su naturaleza, operaciones sin asiento y auxiliares que no coinciden.

**Informe económico a las bases.** Cada dos meses, o entre las fechas que se elijan hasta un año: con cuánto dinero se empezó, cuánto entró, en qué se gastó y cuánto queda, por rubro y por fondo. Va por lo cobrado y lo pagado, sale de los mismos asientos y comprueba que el saldo final coincida con cajas y bancos. Hay un resumen de una página y un detalle por documento, en Excel e impreso.

Los definitivos los revisa, aprueba y emite QUIVO como profesional externo.

| Tarea | Contadora | Auxiliar | Secretaria de ahorro | Delegado | Fiscalizadores | QUIVO |
| --- | --- | --- | --- | --- | --- | --- |
| Cobrar hojas | Sí | Sí | No | Apagado | No | Sí |
| Registrar ahorro | Sí | Sí | Sí | Apagado | No | Sí |
| Egresos y traspasos | Sí | No | No | No | No | Sí |
| Registrar deudas y sus pagos | Sí | No | No | No | No | No |
| Ajustar inventario por conteo | Sí | No | No | No | No | Sí |
| Pasar una deuda a otra cuenta o persona | Sí | No | No | No | No | No |
| Pasar un ahorro al socio correcto | Sí | No | No | No | No | Sí |
| Asiento manual | Sí | No | No | Solo ver | Solo ver | Sí |
| Anular | Sí | No | No | No | No | Sí |
| Cerrar el día y el mes | Sí | No | No | No | No | Sí |
| Diario, Mayor, Sumas y Saldos | Sí | No | No | Solo ver | Solo ver | Sí |
| Estados financieros preliminares | Solo totales | No | No | No | No | Con detalle |

El delegado solo mira. Vender hojas y registrar ahorro están apagados para su usuario; QUIVO los puede habilitar por separado en Configuración si hace falta.

Cada operación guarda quién la hizo y a qué hora. Los cambios de configuración quedan en la bitácora.

## Qué funciona hoy y qué falta

El registro diario, los libros y el cierre del día y del mes están publicados. El 25 de diciembre se cargaron el plan de cuentas, las cajas, los precios principales, los socios y los vehículos. Todavía no hay ninguna operación registrada.

| Tema | Estado |
| --- | --- |
| Cobros, ahorro, egresos, traspasos, deudas, materiales | Funciona |
| Asiento manual, Diario, Mayor, Sumas y Saldos, conciliación | Funciona |
| Arqueo, cierre del día, pase a banco, cierre de mes | Funciona |
| Saldos de apertura | Funciona |
| Balance y Estado de Resultados preliminares | Funciona |
| Flujo de Efectivo, Cambios en el Patrimonio y Notas, preliminares | Funciona |
| Glosa completa, Diario y Mayor con el formato de la dirección, hasta la gestión completa | Funciona |
| Comisiones, intereses y egresos por banco | Funciona |
| Cambio de fecha del pase al banco | Funciona |
| Garantías con retención por daños | Funciona |
| Ajustes controlados de deudas, ahorro e inventario | Funciona |
| Delegado solo para ver, con cobros habilitables | Funciona |
| Enlace entre un recibo anulado y el correcto | Funciona |
| Informe económico a las bases | Funciona |
| Plan de cuentas, cajas, precios principales, socios y vehículos | Cargados el 25 de diciembre |
| Bancos y precios menores | Faltan los datos de la contadora. Sin un banco cargado no hay pase automático |
| Libros con el encabezado y los niveles de la dirección (versión 3), año anterior en los estados definitivos y ajuste de valor del inventario | Funciona |
| Deuda contable de hojas no pagadas al cierre del año (`1120103`) | Funciona |
| Cobros con talonario durante un corte | Funciona |
| Registro de activos fijos | Funciona |
| Devolución del ahorro | Funciona |
| Asiento de cierre y traslado del resultado | Funciona; antes hay que elegir las cuentas del cierre |
| Estados financieros definitivos, revisados y emitidos por QUIVO | Funciona |
| Código propio para la subcuenta de cada socio y vehículo | Funciona |
| Ajuste por tipo de cambio e ingresos en dólares | Funciona; antes hay que elegir las cuentas del ajuste |
| Depreciación calculada por el sistema, venta y baja de activos | Funciona; antes hay que elegir las cuentas y la vida útil de cada categoría |
| Planillas, aguinaldo y finiquito, con sus asientos | En construcción: falta el registro de trabajadores. Hoy el pago se registra como egreso |
| Distribución por fondo y traspasos entre fondos | Funciona; antes hay que elegir las cuentas del traspaso |
| Egresos sin elegir fondo, plan de pagos y nueva fecha del saldo | Funciona |
| Carga del extracto del banco | Funciona |
| Conciliación con el extracto del banco | Funciona. No hace asientos |

### Cambios que pidió la contadora el 23 de diciembre

- **Hechos:** plan de pagos en cuotas; cobrar una parte de una deuda de pago único y poner nueva fecha al saldo; egresos sin elegir fondo; Mayor de cada deudor.
- **Hecho:** el ahorro contado pasa al banco de ahorros con un asiento automático. La glosa se modifica antes de confirmar y la fecha, después del cierre.

## Puntos que confirma la contadora

Ya respondidos el 24 de diciembre: el ahorro queda como pasivo y no sale del Balance General; la cuenta del plan de pagos sale del origen de la deuda; y en los egresos no se elige fondo.

1. **Traspaso entre fondos.** ¿Qué cuenta va en el Debe y cuál en el Haber?
2. **Comisiones e intereses del banco.** Van a gasto y a ingreso. ¿A qué cuenta de cada uno?
3. **Garantía retenida por daños.** Va a Bolsa Común. ¿Sirve la cuenta `4310101`?
4. **Ajuste de valor del inventario.** Si el costo promedio de un artículo queda fuera de lo normal, se corrige con un ajuste de valor. ¿A qué cuenta va la baja y a cuál la subida?
5. **Ajustes de cierre.** ¿Cuáles usa el sindicato? El ajuste por inflación y el de UFV están apagados.

## Anexo: conceptos de cobro con su cuenta y su fondo

De esta lista ya están cargados los conceptos con precio confirmado. Los demás esperan su precio: 10004, 10005, 10006, 10007, 10009, 10013, 10014, 10020, 10023, 10024, 10025, 10035, 10038, 10045 y 10051. En todos, el Debe es la caja de quien cobra y el Haber es la cuenta indicada. La garantía de alquiler no está en la lista porque se registra en Cuentas.

| Código | Concepto | Cuenta al Haber | Fondo |
| --- | --- | --- | --- |
| 10000 | Hoja de ruta | `4110101` | Reparto en cinco fondos |
| 10010 | Nivelación de hojas | `4110102` | Reparto en cinco fondos |
| 10001 | Frecuencia radiomóvil | `4110201` | Bolsa Común |
| 10002 | Frecuencia camionetas | `4110202` | Bolsa Común |
| 10003 | Frecuencia anual de volquetas | `4110203` | Bolsa Común |
| 10004 | Cambio de nombre | `4110401` | Bolsa Común |
| 10005 | Cambio de herramienta | `4110402` | Bolsa Común |
| 10006 | Afiliación radiomóvil | `4110301` | Bolsa Común |
| 10041 | Afiliación camionetas | `4110302` | Bolsa Común |
| 10045 | Afiliación volquetas | `4110303` | Bolsa Común |
| 10007 | Habilitación FAS | `4110406` | Bolsa Común |
| 10023 | Habilitación doble herramienta | `4110403` | Bolsa Común |
| 10038 | Cambio de modalidad | `4110404` | Bolsa Común |
| 10024 y 10039 | Certificaciones | `4110405` | Bolsa Común |
| 10013 y 10020 | Venta de línea, línea nueva | `4110304` | Bolsa Común |
| 10019 | Cuota sindical | `4120101` | Administración |
| 10042 | Pro-Canastón adicional | `4120103` | Pro-Canastón |
| 10043 | Pro-Canastón radiomóvil | `4120104` | Pro-Canastón |
| 10014 y 10051 | Multas por inasistencia | `4120201` | Bolsa Común |
| 10035 | Multa por retraso | `4120202` | Bolsa Común |
| 10011 | Alquiler de departamento | `4130101` | Bolsa Común |
| 10033 | Alquiler de lavadero | `4130102` | Bolsa Común |
| 10034 | Alquiler de auditorio | `4130103` | Bolsa Común |
| 10009 | Tiquete de lavadero | `4130104` | Bolsa Común |
| 10025 | Servicio de transporte | `4130105` | Bolsa Común |
| 10016 | Reposición de material | `4130106` | Bolsa Común |
| 40000 | Ahorro de afiliado | `2140101` (pasivo) | No corresponde: no es un ingreso |
| 1030 | Intereses bancarios | `4210101` | Bolsa Común |
| 10027 | Otros ingresos | `4310101` | Bolsa Común |
