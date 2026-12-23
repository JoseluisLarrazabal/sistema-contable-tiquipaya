# Respuestas de la contadora del 22-dic por la tarde (SIS-175, por medio de Anett)

Lo que dijo el CEO el mismo día está en `aclaraciones-ceo-2026-12-22.md` y prevalece.

| Tema | Respuesta | Qué se hace |
|---|---|---|
| Días de atención | De lunes a viernes, más los feriados nacionales | El pase a banco salta sábado, domingo y feriados (`feat/reglas-hojas`) |
| Volqueta sin pagar | No puede trabajar. No hay fecha límite en el año | Ya es así: la gestión figura como debida |
| Asiento de fin de año por hojas debidas | Entran también quienes dejaron de trabajar y quienes están en plazo. Lo hace la contadora en el libro diario | Se mantiene `plan-deuda-hojas.md`: el sistema calcula y ella lo registra |
| Plan de pagos | Es excepcional, se acuerda fuera del sistema con el delegado y se cancela de a poco | El CEO admite la excepción y el sistema bloquea la venta. Alcance mínimo: la contadora autoriza a seguir comprando, con motivo |
| Traspasos entre fondos (SIS-166) | Los define la contadora y avisa al delegado. Se imprime y firman el delegado y el responsable de caja | No se pide autorización en el sistema. Falta definir el asiento |

**Sin resolver, repreguntado en SIS-175:** camioneta Bs 70 (¿semana o mes?), precios de radiomóvil y volqueta de 2023 a 2025 (solo dijo «90 Bs»), si el delegado y la secretaria de ahorro llevan una caja cada uno, la regla de 12 con semanas atrasadas, el vehículo nuevo a mitad de año y la compra anulada con ventas posteriores.

## PR de Anett del 22-dic, revisados por el chairman

| PR | Resultado |
|---|---|
| #57 ahorro fuera de plazo (SIS-164) | Sigue: actualizar con `main`, migración `20270112…`, prueba 128 y no quitar a la auxiliar el ahorro sin hoja |
| #58 ticket de 80 mm (SIS-23) | En espera: la L3310 no usa rollo y falta saber si hay otra impresora |
| #59 ajustes de caja, #61 entrega de efectivo | No se unen: guardan una fila que no mueve la caja ni el libro. Lo cubren el cierre del día y las cuatro cajas (SIS-177) |
| #60 traspasos entre fondos (SIS-166) | En espera: falta el asiento |
