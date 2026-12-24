# Plan: nivelar varias gestiones y un recibo por varias frecuencias (KAR-03, AUX-02)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | CEO y Anett, 21-dic (`fuentes/aclaraciones-ceo-2026-12-21.md`) |
| Rama | `feat/nivelacion-y-frecuencias` |
| Límite real | Antes del 28-dic: cambia lo que cobra la ventanilla y la forma del recibo, que es inmutable |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

## A. Nivelar todas las gestiones que se deben

1. Para comprar la primera hoja de G, **todas** las gestiones anteriores con datos tienen que estar al día, no solo G−1. No hay límite de años. El mínimo no cambia: 48, o 52 si no compró ninguna.
2. «Con datos» es lo mismo que hoy: hojas previas cargadas, o una gestión que el sistema cubrió entera. G−1 sigue siendo obligatoria (`sin_datos` bloquea). Una gestión más antigua sin datos **no** bloquea: el sistema no puede inventar esa deuda; la contadora la carga si existe.
3. Se nivela de la más antigua a la más nueva, una gestión por recibo. Nivelar una gestión con otra más antigua en falta se rechaza y dice cuál va primero.
4. `cobro_vehiculo` informa la gestión que toca y la lista completa de lo que se debe, con hojas e importe de cada una y el total. La pantalla lo muestra antes de cobrar.
5. Hojas previas: se pueden cargar gestiones más antiguas que G−1. Se rechaza corregir una gestión si el vehículo ya tiene hojas vivas de cualquier gestión posterior.
6. Anular una hoja o una nivelación de G se rechaza si deja a G en falta y hay hojas vivas de **cualquier** gestión posterior. Tampoco se anula la nivelación de una gestión si hay otra viva de una gestión posterior que se cobró después.
7. Precio: el vigente el día del pago (pendiente de la contadora).
8. **Canastón:** nivelar tarde libera la venta pero no da derecho al Canastón de una gestión pasada. Si la gestión no tiene fecha límite configurada, se usa el último sábado de la semana 52 (contadora, 17-dic, punto 02).

## B. Un recibo por varias semanas de frecuencia

1. `cobrar_frecuencias` emite **un solo recibo** con cantidad N y el importe total, no uno por semana. El kardex sigue teniendo una fila por semana.
2. El recibo dice «Semana 49, 50, 51 y 52» bajo el concepto. Si cruza de gestión, indica la gestión de cada grupo.
3. Anular el recibo libera todas sus semanas juntas.
4. Hoja de ruta (CEO, 21-dic: «cuando se nivele no se da hoja, solo cuando paga para trabajar»):
   - La semana actual y la siguiente salen como siempre: una hoja y un recibo HR por semana.
   - Las semanas **ya transcurridas** (lunes anterior al de esta semana), exigidas o elegidas a mano, no llevan hoja: salen todas juntas en un recibo del concepto de nivelación (uso `nivelacion`, su serie, su tarifa y su regla de asiento), como RECIBO-COBRO con la lista de semanas. Sin ese concepto o su tarifa no se pueden cobrar; el resto funciona igual.
   - Siguen siendo semanas de su gestión (filas de `kardex_cobro` de tipo `nivelacion` con semana): cuentan para las 48 y el Canastón, se ven pagadas, no se pagan dos veces y anular el recibo las libera juntas. Un cobro puede llevar atrasadas, hojas y ahorro.
5. Un recibo de una sola semana queda igual que hoy. Los recibos ya emitidos se siguen leyendo e imprimiendo.
6. La unicidad por vehículo, gestión y semana, la idempotencia por clave y el orden de bloqueos se conservan.

## C. La misma regla para todas las modalidades

Confirmado con la contadora por Anett y precisado por el CTO el 21-dic: «para todos es la misma ley, mínimo 48 y pueden nivelarse todos». Reemplaza dos respuestas del 17-dic: que el radiomóvil no tiene Canastón ni bloqueo, y que la volqueta paga una vez al año.

1. Hoja de ruta, camioneta, radiomóvil y **volqueta** pagan **por semana**, con el mismo calendario de 52 semanas, el mismo mínimo (48, o 52 si no pagó ninguna), la misma nivelación, el mismo bloqueo de la primera semana de una gestión nueva y las mismas reglas del Canastón. Un solo cálculo de faltante, con los mismos parámetros.
2. Solo cambian el **concepto y su tarifa** (la volqueta tiene la suya) y el **recibo**: la hoja de ruta, uno por semana en su formulario; las frecuencias, uno solo por las N semanas (parte B).
3. **Nivelar una frecuencia** cobra el faltante con el concepto y la tarifa de esa frecuencia. Es una línea con gestión y cantidad, sin semana. No hace falta un concepto de nivelación por modalidad; el de las hojas sigue como está.
4. El **pago anual desaparece**: el concepto que tenía el uso `frecuencia_anual` queda **sin uso** (conserva su tarifa y su historial), para no vender semanas al precio de un año, y se quita `cobrar_frecuencia_anual`. La volqueta no se puede cobrar hasta que Contabilidad cargue el precio semanal y asigne el uso `frecuencia_volqueta`. Quien no pagó sus semanas las paga juntas al nivelar. Pagar por adelantado llega hasta la semana siguiente a la actual, igual que en las demás modalidades. Producción está vacía: no hay pagos anuales que convertir.
5. **Hojas previas** pasa a ser «semanas previas» para todas las modalidades. Sin ese dato de la gestión anterior, la primera venta se bloquea, igual que con las hojas.
6. Taxis y minibuses siguen sin cobro hasta conocer su régimen.

**Decidido por el CTO (21-dic, noche):** «la volqueta también paga semana a semana, lo del único pago es para cuando no pagan y quieren Canastón, es el mismo procedimiento para todos». Quedan firmes los puntos 1 a 5, incluido el bloqueo de la primera semana. El «pago único en diciembre» del que hablaban Anett y la contadora es la nivelación. Falta el precio semanal de la volqueta (SIS-141): sin él no se le puede cobrar.

**Consecuencia para el arranque:** antes del 28-dic la contadora tiene que cargar las semanas de 2026 de **todos** los vehículos, también radiomóviles y volquetas. Sin eso no se les puede cobrar la semana 1.

## D. Volver después de una inactividad total

Decidido por el CEO el 21-dic: un año y medio sin trabajar son **52 + 26 = 78 semanas** («¿por qué no pagaría las 26?»). La contadora había dicho el 17-dic que solo se nivela la gestión anterior; se le confirma el 22-dic.

1. Quien no compró **ninguna** semana en G−1 paga, para volver, la nivelación de G−1 (52) y las semanas de G ya transcurridas (`app.semanas_retorno`). Quien compró alguna solo completa 48.
2. «Ya transcurridas» son las semanas 1 a 52 de G anteriores a la semana en que vuelve, **aunque su placa o su titularidad no estuvieran vigentes** (se paga todo el tiempo sin trabajar). La semana en que vuelve la marca la venta de una semana **en curso o futura el día en que se cobra**: pagar solo atrasadas no es volver a trabajar. De esas ventas, sea L la primera vigente: vuelve en la fecha más antigua entre las vigentes y las anuladas después de L (las que ya estaban anuladas al hacer L no cuentan). Sin ninguna vigente, hoy. Un vehículo de verdad nuevo (exento, o registrado después de terminar G−1) no debe nada.
3. Son ventas normales de G: tienen su número de semana y cuentan para las 48 de G. En hoja de ruta las transcurridas van sin hoja, en un recibo de nivelación (parte B, punto 4), y la semana en que vuelve con su hoja; en frecuencias, un solo recibo. El CEO, el 21-dic: «si no trabaja 2 años, 3 meses y 1 semana debe pagar el total de semanas» (52 + 52 + 14, y la semana 15 aparte).
4. La base rechaza el cobro que omita alguna. La ventanilla las muestra elegidas y no deja quitarlas.
5. No se exige ninguna si G tiene semanas previas cargadas, exención o nivelación: no se sabe cuáles son las que faltan.
6. Si se anula una de esas semanas, el cobro siguiente la vuelve a exigir; anular la primera venta no mueve la semana de vuelta si ya había otra vigente de una semana en curso. Sin ninguna venta de ese tipo vigente en G, se exige todo lo transcurrido hasta hoy.
7. Un vehículo dado de alta a mitad de G−1 y sin ninguna semana sí entra en la regla. La **baja formal también paga** el tiempo fuera mientras la contadora no diga otra cosa. Las altas y bajas a mitad de gestión siguen pendientes (SIS-113).

**Alcance en 2027:** puede afectar desde enero a los vehículos con 0 semanas en 2026.

## Verificación

- Vuelta: 0 semanas y 1 semana en G−1; venta que omite una exigida; anulación; frecuencias en un solo recibo; semanas previas y exención.
- Las mismas pruebas de mínimo, bloqueo, nivelación y Canastón para hoja de ruta, radiomóvil y volqueta: 48, 47 y 0 semanas, con y sin datos previos.

- pgTAP: debe dos y tres gestiones; orden; hueco sin datos en el medio; 0, 26, 40 y 48 hojas; anulaciones; hojas previas antiguas; Canastón con nivelación tardía, con y sin fecha límite.
- pgTAP: una, cuatro y 53 semanas en un recibo; cruce de gestión; una semana ya pagada rechaza todo; anular libera todas; reintento con la misma clave y otro orden.
- Concurrencia: dos cajas cobran semanas que se superponen; nivelar y vender a la vez.
- Mutación: volver a mirar solo G−1, y quitar la unicidad por semana, hacen fallar una prueba.
- Navegador: cobrar cuatro frecuencias y ver un recibo; vehículo con dos gestiones pendientes.
