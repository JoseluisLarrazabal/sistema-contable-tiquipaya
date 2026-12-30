# Plan: lista de la contadora del 30-dic

| | |
|---|---|
| Origen | CTO, 30-dic-2026: foto de la boleta de pago, filtro en «Control de ingresos y egresos de caja», siete puntos de la contadora y mensaje de Anett de las 11:16 sobre el arqueo en Reportes |
| Ramas | `feat/boleta-formato` y `feat/reportes-filtro-arqueo` (A); `feat/lista-contadora-30-dic` (B) |
| Estado | En construcción |

## Decisiones del CTO (30-dic)

1. **Recibo del cobro.** Reemplaza la regla del 29-dic («el ahorro va en el mismo recibo»). El precio de la semana actual ya va en la hoja de ruta, así que no se repite en rollo.
   - Semana actual, al día: hoja de ruta en su formulario y, en rollo, solo el recibo del ahorro. Sin ahorro no sale nada en rollo.
   - Con nivelación (debe 7 y paga la 8): un recibo en rollo por las 7 semanas niveladas, con su importe y cuáles son; otro en rollo solo por el ahorro; y la hoja de ruta de la 8.
   - **Ahorro nivelado** (CTO, 30-dic, después): si junto con las semanas se nivela también su ahorro, el recibo de la nivelación lleva los dos importes: «Semanas 1, 2 y 3 niveladas, 270 Bs» y «Ahorro nivelado, semanas 1, 2 y 3, 30 Bs». El ahorro de la semana actual sigue en su propio recibo.
     Hoy el cobro guarda un solo ahorro: hay que registrar por separado el nivelado y el de la semana actual.
   - **Cuánto ahorro nivelado** (CTO, 30-dic): con ahorro fijo, «Ahorro nivelado» viene escrito (habitual × semanas niveladas, desde el inicio del ahorro) y se recalcula al marcar semanas; la actual, igual con las suyas. Los dos se pueden cambiar, también a cero, y lo escrito manda en su campo. Sin habitual salen vacíos. Cambiarlos no cambia el habitual: solo «Guardar como ahorro habitual». Una semana que ya tiene ahorro guardado no se propone otra vez.
   - Las frecuencias y el derecho al trabajo no tienen formulario: siguen con su recibo en rollo.
2. **«Crear ahorro».** Se borra la pantalla. El ahorro se recibe solo en Cobrar, con la hoja. Reemplaza el pedido del CEO del 28-dic.
3. **Bitácora.** Fiscalización deja de verla; conserva Reportes y Contabilidad. Reemplaza la autorización del 29-dic. El auditor externo tampoco la verá con ese rol: si la necesita, se le da otro acceso.
4. **CxC.** Las opciones se quedan como están. Se agrega un botón para ver los planes de pago.
5. **Kardex de ahorros.** Sección nueva en Ahorros: socios por periodo y estado («Devuelto» o «Por devolver»), con impresión en carta o PDF.
6. **Cobro de CxC.** Recibo en rollo y asiento en el diario: ya construido, se comprueba. El cobro no crea un segundo ingreso: el ingreso nació con el plan de pagos.
7. **Condonar hojas.** Se amplía a las semanas «Por venir», con motivo. Sigue siendo la única condonación del sistema, solo en hojas de ruta y solo de Contabilidad.
8. **Boleta de pago.** Con el formato de la foto del sindicato (22-dic), dos por hoja carta. La foto tiene datos personales: no se versiona.
9. **Reportes.** Filtro en los controles de caja (pantalla, papel y Excel) y una pestaña «Arqueo» que imprime lo que entró y salió de una caja, con el conteo y las firmas.

## Trampas

- Condonar una semana que no empezó no puede bajar lo que se debe hoy ni contar para el Canastón.
- Con un filtro puesto, los saldos de la caja siguen siendo los de toda la caja: el papel tiene que decirlo.
- Migraciones: A usa `20270303000000` (prueba 247); B, `20270304000000` (pruebas 248 en adelante).

## Verificación

pgTAP, pruebas unitarias, typecheck, lint, build y recorrido con Playwright en copias locales con datos ficticios, con los PDF de cada papel.
