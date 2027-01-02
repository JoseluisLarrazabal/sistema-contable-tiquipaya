# Revisión contable y funcional (1-ene-2027)

Pedida por el CTO el 1-ene-2027: «verifica a nivel contable y funcional el sistema, haz una tanda de revisiones de funcionalidad y edge cases».
Producción se miró solo en lectura. Lo demás se hizo en una copia local con personas y datos ficticios.

## Resultado

Las cuentas cuadran. Se encontraron y corrigieron dos defectos; ninguno había dañado datos.

| Defecto | Qué pasaba | Corrección |
|---|---|---|
| Activos fijos | Se podía anular el asiento de la compra de un activo y después depreciarlo, reclasificarlo o darlo de baja: la cuenta del activo quedaba en negativo. En producción todavía no hay activos | `20270310900000_activo_compra_anulada`, prueba 264 |
| «Falta pagar» lento | Con los vehículos reales tardaba 2,4 s de media y hasta 7,9 s; a los 8 s se corta. Cinco fallos el 30-dic | `20270310800000_falta_pagar_rapido`: con 962 vehículos ficticios, hojas de 0,89 a 0,49 s, frecuencias de 1,93 a 0,64 s, semanas sin comprar de 2,08 a 0,73 s y Canastón de 1,18 a 0,80 s, con el mismo resultado |

### Regla de los activos desde ahora

- El asiento de la compra no se anula si el activo ya tiene depreciación, mejora, reclasificación, deterioro o baja. Se anulan antes esos registros, o se registra el asiento corregido y se anota su número en la ficha.
- Con ese asiento anulado, el activo no se deprecia, no se mueve y no se da de baja hasta anotar el asiento que vale.
- Para reclasificar un activo o darlo de baja, su ficha tiene que decir el número del asiento de su compra, o el de los saldos de apertura. La compra con «Nuevo activo» lo anota sola. Si nunca estuvo en los libros, se da de baja sin asiento.
- El costo de un activo no sale de una cuenta que no lo tiene.

## Qué se comprobó

**Producción (20 operaciones de prueba y 23 asientos):** ningún asiento descuadrado, ninguna operación sin asiento, sin saltos ni repetidos en recibos y asientos, caja e inventario iguales al mayor, ninguna semana vendida dos veces, ningún vehículo activo sin titular.

**Operaciones al azar (local):** más de 4.000 acciones con los seis roles por la misma vía que usa la aplicación, con importes límite, anulaciones, cierres del día y cruce de año. Tras cada tanda: asientos cuadrados, caja, deudas, inventario y ahorro iguales al mayor, sin cajas negativas ni saltos de numeración. Todo rechazo salió con un mensaje en español.

**Reportes contra los asientos:** Sumas y Saldos, Diario, Mayor, Estados financieros, Flujo, Cambios en el patrimonio, Informe a las bases, Caja, Conciliación, Activos, Materiales, Ventas, Ahorros, Obligaciones y Fondos, en 14 periodos y dos gestiones. Sin diferencias fuera de la del defecto corregido.

**Cierre de gestión:** ajustes, doce meses cerrados, revisión, aprobación, cierre, emisión, reapertura y segundo cierre. Un asiento de 2027 con la gestión cerrada se rechaza. La anulación en 2028 de un recibo de 2027 queda con fecha de 2028.

**Cálculo independiente, al centavo:** planilla con ingreso y retiro a mitad de mes y aumento a mitad de mes, aporte sobre lo ganado, aguinaldo, indemnización, desahucio, vacación y finiquito; deuda en dólares con tres pagos y dos ajustes por tipo de cambio, que termina en cero.

**Pantalla (Egresos y 18 pantallas de Contabilidad):** importes 0, negativo, letras, «1,234» y más de 999.999,99 se rechazan con explicación; tres clics seguidos registran un solo egreso; volver y recargar no lo duplica; repetir el mismo pago pregunta antes; con la sesión vencida se conserva lo escrito.

## Normal, aunque llame la atención

- Un recibo en dólares anulado después del ajuste de fin de mes deja unos bolivianos sin dólares en la cuenta. El ajuste del mes siguiente los limpia (comprobado).
- Los egresos se pagan solo en bolivianos; la pantalla no ofrece la caja en dólares.
- Aportes patronales, RC-IVA y bono de antigüedad no se calculan: decisión del 22-dic, «sin impuestos».

## Configuración en producción

El 1-ene-2027 el CTO pidió revisar qué de esta lista ya estaba respondido y después aplicarlo («aplica lo ya respondido»). Varios puntos no eran faltantes.

**Aplicado con `20270311000000_bancos_de_destino_y_cuentas_del_cambio`:**

- **Banco de cada caja.** Al cerrar el día, las cajas generales de la Contadora y de la Auxiliar pasan al banco general (22-dic), y sus cajas de ahorro, al banco de ahorros (23-dic, SIS-198; reemplaza el «a mano» del 22-dic). La de dólares no se deposita (22-dic, SIS-145). Las del Delegado y de Secretaria quedan sin destino: están en cero, no tienen responsable y las respuestas solo nombran las cuatro cajas de arriba. `catalogos.csv` les propone banco general y de ahorros; si se usan, se elige en la pantalla.
- **Ajuste por tipo de cambio:** ganancia `4210202` y pérdida `6310202` ([lineamiento enviado por el CEO, 22-dic](fuentes/lineamiento-caja-me-custodia-v1.md)). Sin el fondo, el ajuste todavía no se puede registrar.

Se cambia en Configuración, «Traspasos y ahorro en dólares». La migración no pisa lo que ya estuviera elegido.

**Al cerrar el primer día,** pasa al banco todo lo contado en esas cajas, también los cobros de prueba que no se hayan limpiado. El ahorro pasa salvo que se desmarque; para devolverlo en efectivo hay que traerlo antes del banco con un traspaso.

**Ya estaba resuelto, no falta nada:**

- **Faltante y sobrante:** la contadora revisa la causa y autoriza el ajuste (22-dic, SIS-145). Las cuentas `6410101` y `4310103` ya rigen.
- **Fecha límite del Canastón:** último sábado de la semana 52 (contadora, 17-dic); el sistema ya lo calcula.
- **Gastos «sin fondo»:** es lo que pidió la contadora («no hay fondos en egresos», 24-dic, SIS-190).

**Falta una respuesta del sindicato:**

1. Fondo del ajuste por tipo de cambio, y fondo de sueldos, aguinaldos y finiquitos. Propuesta: Administración.
2. Cierre de gestión: resultado `3310101`, excedentes `3210101` y déficits `3210102` son propuesta nuestra (SIS-167).
3. Planillas: trabajadores con cargo, sueldo y fecha de ingreso; bonos y descuentos; salario mínimo; 3 meses de desahucio y aguinaldo proporcional desde 3 meses (SIS-175).
4. Lista de quién debe hojas y frecuencias de 2026: la pasa el CTO.
5. Si 2 vehículos cargados a mano el 28 y el 31-dic son reales o de prueba (las placas las tiene el CTO).

## No verificado

Impresión en papel, Windows y concurrencia con muchos usuarios a la vez en producción.

## Publicado

El 1-ene-2027 hacia las 20:08, con el PR #232 y el permiso permanente del CTO. Respaldo previo `~/respaldos-smtt/respaldo-2027-01-01-2003.tar.age`, comprobado que se abre. En producción, los cálculos internos de «Falta pagar» tardaron entre 0,45 y 0,58 s cada uno. No se midió la pantalla completa con una sesión real. No hay marcha atrás por migración: se corrige con otra o se restaura el respaldo.
