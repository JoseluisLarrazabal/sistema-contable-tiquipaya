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

## Falta configurar en producción (del sindicato)

1. **Cierre del día:** banco de destino de cada caja y cuentas de faltante y sobrante del arqueo.
2. **Cierre de gestión:** cuentas de resultado, excedente y déficit.
3. **Dólares:** cuentas de ganancia y pérdida por tipo de cambio, y su fondo.
4. **Planillas:** parámetros laborales, conceptos, cuentas y trabajadores, si se van a usar.
5. **Gestión 2026:** fecha límite de regularización, y el dato de hojas de 2 vehículos.
6. Hay conceptos de egreso sin fondo: esos gastos salen como «sin fondo» en el informe por fondos.

## No verificado

Impresión en papel, Windows y concurrencia con muchos usuarios a la vez en producción.

## Publicado

El 1-ene-2027 hacia las 20:08, con el PR #232 y el permiso permanente del CTO. Respaldo previo `~/respaldos-smtt/respaldo-2027-01-01-2003.tar.age`, comprobado que se abre. En producción, los cálculos internos de «Falta pagar» tardaron entre 0,45 y 0,58 s cada uno. No se midió la pantalla completa con una sesión real. No hay marcha atrás por migración: se corrige con otra o se restaura el respaldo.
