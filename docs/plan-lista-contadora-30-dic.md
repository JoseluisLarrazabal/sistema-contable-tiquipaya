# Plan: lista de la contadora del 30-dic

| | |
|---|---|
| Origen | CTO, 30-dic-2026: foto de la boleta de pago, filtro en «Control de ingresos y egresos de caja», siete puntos de la contadora y mensaje de Anett de las 11:16 sobre el arqueo en Reportes |
| Ramas | `feat/boleta-formato` y `feat/reportes-filtro-arqueo` (A); `feat/lista-contadora-30-dic` (B) |
| Estado | **En producción:** A en #211 y #212 (30-dic), B en #213 (31-dic) |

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

## Cómo quedó (rama `feat/lista-contadora-30-dic`)

Migraciones `20270304000000` a `20270304500000` (una por tema; ninguna borra ni corrige datos), pruebas 248, 249 y 250, y `supabase/tests/migraciones_sobre_datos.sh` (las seis se aplican sobre una base con cobros, ahorros, una devolución y condonaciones; borra la base local, no corre en CI).

1. **Rollo.** Al pedir el rollo, el servidor (`recibos_de_grupo`) deja fuera las hojas mientras la hoja de ruta se imprima; con la hoja apagada en Configuración las manda y su línea sale en rollo. Decide lo que llega del servidor, no el ajuste que el navegador tenga leído. El ahorro nivelado es una segunda operación AH del mismo cobro, marcada en `app.ahorro_nivelado` con sus semanas. Los ahorros anteriores no tienen marca y salen en su propio recibo. Una hoja sola que se anula no tiene reimpresión «ANULADO» en rollo.
   - **No proponer dos veces.** `cobro_vehiculo` da las semanas que ya tienen ahorro del titular: las del ahorro nivelado y las hojas del cobro con el que entró el ahorro de la semana (sus atrasadas, solo si no tuvo hojas). De un ahorro suelto, pasado a otro vehículo o de atrasadas cobradas junto con una hoja la base no guarda la semana: esas no se descartan.
   - **«Guardar como ahorro habitual»** con dos campos usa el que se escribió a mano; si se tocaron los dos o ninguno, el de la semana actual. Guardar no cambia lo que se cobra: los dos importes visibles quedan como están mientras no cambien las semanas marcadas.
2. **«Registrar ahorro»** borrada: `/ahorros` lleva a «Devolución» (Auxiliar, a «Ahorro habitual»). `registrar_ahorro` queda en la base: la usan otras funciones y las pruebas. `ahorros_de_hoy` queda para la web publicada.
3. **Bitácora.** Fuera para Fiscalización en el menú, las direcciones, el Excel y la base. `activo_historial` e `imprimir_recibos` leen la bitácora por dentro y siguen igual.
4. **Planes de pago.** El «Estado de cuenta» en Excel de una persona va completo aunque el filtro de planes esté puesto. La base no guarda el caso de una deuda: «plan» es una por cobrar con más de una cuota. Entran también los préstamos y deudas reconocidas repartidos en cuotas; un plan de una sola cuota no aparece.
5. **Kardex de ahorros** en `/ahorros/kardex`. Filtros «Con saldo por devolver» (saldo mayor que cero al «hasta») y «Con devoluciones» (en el periodo); quien cobró una parte sale en los dos, como «Devuelto en parte». Con un «hasta» pasado, lo anulado o pasado a otro socio después de esa fecha todavía cuenta: un periodo ya impreso no cambia. El ahorro sin vehículo sale como «Sin vehículo».
6. **Cobro de una deuda por cobrar:** ya estaba; comprobado en local.
7. **Condonar «Por venir».** Solo de la gestión en curso (y las de la siguiente que Cobrar ya ofrece). Cuenta para el mínimo recién cuando llega su lunes; antes no cambia lo que se debe, «lo que falta» ni el Canastón. El kardex dice cuántas condonadas aún no llegan.
   - **Cambio de titular.** El motivo era del socio: transferir se rechaza si hay condonadas que empiezan después de la fecha del traspaso, y dice cuáles; las que empiezan antes no estorban. Lo mismo al corregir el titular por otra persona (no hay fecha de traspaso: estorban las que aún no llegaron) y al reactivar a nombre de otro. Una baja con alta nueva de la misma placa no necesita nada: el vehículo nuevo nace sin condonaciones.

Al desplegar: con la web anterior publicada, Fiscalización ve el menú «Bitácora» y la base le niega el dato; el cobro sigue funcionando sin el ahorro nivelado.

### Límites, sin construir

- **Se queda así (CTO, 31-dic):** anular solo la hoja, o solo las semanas atrasadas, deja vivo su ahorro, porque la plata sigue en caja (regla anterior a este cambio; el ahorro nivelado sigue igual).
- El ahorro suelto tampoco entra por el talonario: solo con su hoja en «Hojas y frecuencias».
- `app.ahorro_nivelado` debe entrar en la limpieza de datos de prueba antes de arrancar.
- Un concepto «hoja» con una serie distinta de HR solo se logra por la API; la impresión trata como hoja la serie HR.
- **Orden de despliegue:** la base va antes que la web.

