# Aclaraciones del CEO del 22-dic-2026

Llegaron por el CTO, a las 14:15 y 14:18. Los números 1 a 8 son del CEO; el resto es su respuesta al equipo de desarrollo. **Prevalecen sobre lo anotado antes**, y sobre los dos lineamientos del mismo día donde se contradigan. El CTO aprobó además las cinco reglas de [`respuestas-contadora-2026-12-22.md`](respuestas-contadora-2026-12-22.md), salvo lo que esto cambie: no cambia ninguna.

Lineamientos adjuntos: [`lineamiento-devengado-hojas-v1.md`](lineamiento-devengado-hojas-v1.md) y [`lineamiento-caja-me-custodia-v1.md`](lineamiento-caja-me-custodia-v1.md).

## Reglas

| # | Qué dijo | Cómo está hoy | Dónde se construye |
|---|---|---|---|
| 1 | Quien vuelve a medio año recibe el Canastón completo | Igual: las semanas que paga al volver cuentan | — |
| 2 | Dos cuentas de banco: general y de ahorros | Se admiten varias; hay que cargarlas | Configuración |
| 3a | Quien debe años paga el precio que tenía **cada gestión** | Se cobra el precio de hoy | [`plan-reglas-hojas.md`](../plan-reglas-hojas.md) |
| 3b | A fin de año, un asiento de cuenta por cobrar por las hojas que se deben | No existe | [`plan-deuda-hojas.md`](../plan-deuda-hojas.md) |
| 4 | Debe hasta 12 hojas: completa a 48. Más de 12: llega a 52 | Completa a 48 con una sola hoja comprada | `plan-reglas-hojas.md` |
| 5 | No se trabaja en feriados: el pase a banco se fecha el día siguiente al feriado | Solo salta el domingo, si se configura | `plan-reglas-hojas.md` |
| 6 | La contadora validó el flujo de cierre de caja diario | Construido | — |
| 7 | Cuatro cajas: principal y de ahorro, de la contadora y de la auxiliar. Pase automático solo de las principales, al banco general. El ahorro se lleva al banco **a mano** | Una caja por tipo y moneda, compartida. El ahorro solo puede pasar al banco en el cierre | [`plan-cajas-por-responsable.md`](../plan-cajas-por-responsable.md) |
| 8 | Para volver a trabajar se paga todo lo que se debe, salvo un plan de pagos excepcional | Bloquea; no hay plan de pagos | `plan-deuda-hojas.md` |
| 9 | Firman el arqueo solo dos: el **delegado** como supervisor y la contadora o la auxiliar como **responsable de caja** | Se imprimen tres firmas, con fiscalizador | `plan-reglas-hojas.md` |

**3b y el lineamiento de hojas.** El lineamiento dice «no crear una CxC por la sola existencia de una hoja faltante en el kardex». Se leen juntos así: durante el año no nace ninguna deuda contable; al cierre, la contadora revisa y registra una sola vez lo que se debe.

## Plan de cuentas y tarifario

| Tema | Qué dijo | Qué se hace |
|---|---|---|
| Cajas que no existen hoy (chica, dólares, custodia) | No existen, pero el sistema tiene que permitir crearlas | El plan de cuentas ya admite cuentas nuevas en la base; falta la pantalla |
| Venta de líneas | Son **ventas**, no aportes | Cambiar el nombre y la cuenta del concepto 10013 |
| Derecho de trabajo | No está confirmado | No se carga como cobro |
| 10033 | Queda para el alquiler del lavadero; la multa de radiomóvil lleva otro código | Se corrige en el tarifario |
| Precios de Bs 10 | Se mantienen hasta que la contadora los cambie | — |
| Reposición (10016) | Importe variable, motivos ampliables; la auxiliar cobra | Importe libre, ya existe; faltan los motivos |
| «Cuenta auxiliar» | Se llama **subcuenta contable**, con código numérico, saldo y mayor propios | Hecho (CTB-11): `cuenta-persona` y, en las deudas por cobrar, `cuenta-persona-vehículo` |
| Cuentas por cobrar a socios | Detalle por propietario **y vehículo**, con consolidado por propietario | La deuda ya guarda los dos; falta el consolidado |
| Manual de cuentas | No frena nada | — |

**Criterio general:** la configuración inicial responde al sindicato de hoy; lo que hoy no existe se tiene que poder crear después sin programar.

## Cuentas de ahorro que citó el CEO

`1110101` caja M/N, `1110105` caja de ahorros de socios y `2140101` ahorros de afiliados por devolver, con subcuenta por socio. Coinciden con el plan modelo y con lo construido.

## Cuentas que llevan deuda por persona

Salen de la tabla del CEO y del plan modelo. Hay que marcarlas antes de registrar algo en ellas:

| Tipo | Cuentas |
|---|---|
| Por cobrar | `1120101`, `1120102`, `1120103`, `1120201` a `1120203`, `1120301` a `1120303`, `1120602`, `1120603` |
| Por pagar | `2110101` a `2110104`, `2110201`, `2110202`, `2120101`, `2120105`, `2130101`, `2130102` |

El ahorro (`2140101`) y las garantías (`2140103`, `2140104`) llevan subcuenta por persona, pero no son deudas con cuotas: no se marcan.

## Impresoras

La foto que subió Anett es de una **Epson EcoTank L3310**, que es de tinta y de hojas. `DEC-06` la anotó como térmica de 80 mm: es un error. De la impresora de rollo no hay marca ni modelo.

## Boleta de pago, finiquito e impresora térmica (22-dic, 15:03)

| Tema | Lo que dijo | Qué se hace |
|---|---|---|
| Boleta de pago | Mandó el formato; se imprime en la impresora térmica con los datos de la planilla del mes | PLA-02 (SIS-89). Sale en rollo de 80 mm, a una columna, y también en hoja |
| Finiquito | Toma datos de la planilla del mes y de las del año | PLA-04 (SIS-189), junto con el aguinaldo. En hoja: es el formulario del Ministerio de Trabajo |
| Compra de la impresora | Preguntó si basta con que se conecte a Windows | No basta: papel de 80 mm, driver de Windows, USB (y red si la usan varias computadoras) y corte automático. Falta el modelo |

El formato llegó como imagen con datos personales: no se guarda aquí. Trae encabezado del sindicato, nombre, CI, cargo, fecha de ingreso, sueldo, días trabajados, mes, gestión, ingresos, descuentos, líquido pagable en número y letras, y dos firmas. Las dudas para la contadora (aguinaldo de quien no trabajó todo el año, sueldos menores al salario mínimo y copia en hoja) están en SIS-175.
