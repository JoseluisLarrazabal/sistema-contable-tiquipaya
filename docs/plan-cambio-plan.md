# Cambio de versión del plan de cuentas (CTB-07)

**Estado:** construido el 24-dic-2026. Migración `20270206400000_traspaso_plan`, prueba 186, bloque (h) de `supabase/tests/concurrencia_libro.sh`. Es una función para el futuro: hoy hay un solo plan. Se probó con dos planes ficticios.

## Cómo se cambia de plan

Todo en Configuración, «Plan de cuentas» (Contabilidad o Administración):

1. Crear el plan en borrador, importar sus cuentas y activarlo desde el día 1 de un mes. Se puede activar con semanas de anticipación.
2. Aparece «Pasar los saldos al plan nuevo», con las cuentas que cambian de código. Se elige a cuál pasa cada una.
3. El día en que rige, antes del primer cobro, se pulsa «Pasar los saldos». El sistema registra los asientos y pone al día las reglas contables.

Si se pasa más tarde, un cobro de un concepto cuya cuenta cambió de código queda sin asiento hasta entonces. Después, «Contabilizar pendientes» lo resuelve.

## Reglas

- **Qué pasa:** cada saldo del plan anterior, separado por cuenta, socio, fondo y deuda, en bolivianos y en dólares. Van dos líneas por saldo: una lo saca de la cuenta vieja y otra lo pone en la nueva. Hasta 200 saldos por asiento.
- **Los asientos anteriores no cambian** y siguen con las cuentas del plan con que se hicieron.
- **La misma cuenta** es la que tiene el mismo código, clase y moneda en los dos planes: pasa sola. Las demás necesitan equivalencia, a una cuenta de detalle encendida, de la misma clase y moneda.
- **Un código no cambia de significado.** El plan no se activa si reutiliza, con otra clase o moneda, un código que ya se usó, o uno que en un cambio anterior pasó a otro.
- **Si el plan nuevo exige socio** en una cuenta cuyo saldo no lo tiene, ese saldo necesita otra cuenta de destino.
- **Una equivalencia que dejó de servir** (el destino se apagó, o la cuenta pasó a llevar el arqueo o una caja) vuelve a contar como faltante.
- **Dólares con bolivianos que no corresponden** (compras y pagos a tasas distintas): pasan los dólares a la última tasa usada y, aparte, la diferencia en bolivianos.
- **Conservan su código** las cuentas de cajas y bancos, deudas, ahorro, inventario, activos fijos, arqueo, cierre de gestión y traspasos entre fondos. El sistema las busca por su código, también en fechas pasadas. Si el plan nuevo no las tiene, la pantalla lo dice y se agregan con el mismo código.
- **Fecha:** el día en que rige el plan. Si después hubo movimientos en el plan viejo, la del último; si ese mes ya se cerró, hoy.
- **Ingresos y gastos:** pasan los del año en curso. Los de un año anterior sin cerrar se quedan en su plan, porque los salda el cierre de esa gestión.
- **Se puede repetir.** Anular un recibo anterior al cambio deja saldo otra vez en el plan viejo: la sección vuelve a aparecer.
- **No se deshace.** Una equivalencia equivocada se corrige con un asiento manual entre las dos cuentas nuevas. La equivalencia usada no se cambia.

## Decisión del equipo técnico (24-dic)

Los códigos de cajas, deudas, ahorro, inventario y activos no cambian entre versiones, en lugar de guardar un código por versión en cada uno. Unas sesenta funciones y la conciliación a fechas pasadas dependen de ese código. El plan nuevo lo escribe QUIVO, así que conservarlo no cuesta nada.

## Verificado

- Con cajas en Bs y dólares, banco, ahorro, deudas, inventario, ingresos y gastos: cada auxiliar, la conciliación y los totales de los estados dan lo mismo antes y después, y los asientos anteriores quedan idénticos.
- Pasar los saldos después de haber trabajado ese día, y saldos en dólares con bolivianos de signo contrario.
- Dos envíos a la vez: uno pasa los saldos y el otro se rechaza.
- 1.700 saldos en 1,1 segundos en una base local.
- En navegador, en computadora y móvil.

No verificado: el tiempo en la base alojada y el lector de pantalla.
