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
4. La hoja de ruta no cambia: una hoja, un recibo y un número por semana.
5. Un recibo de una sola semana queda igual que hoy. Los recibos ya emitidos se siguen leyendo e imprimiendo.
6. La unicidad por vehículo, gestión y semana, la idempotencia por clave y el orden de bloqueos se conservan.

## C. Radiomóviles y volquetas también completan semanas para el Canastón

Confirmado con la contadora y enviado por Anett el 21-dic: «Frecuencias de radiomóviles, volquetas y hoja de ruta manejan el mismo formato y se cobra el total de semanas para poder nivelarse para poder recibir su canastón». Reemplaza la respuesta del 17-dic («al radiomóvil no se le aplica el Canastón»).

1. **Radiomóvil:** entra en la elegibilidad del Canastón con el **mismo mínimo que la hoja de ruta: 48 semanas** (CTO, 21-dic: «es igual, 48 semanas mínimo para todos»). Usa los mismos parámetros de la gestión, sin uno propio; también el de 52 para quien no pagó ninguna.
2. **Volqueta:** su pago anual cubre el total de semanas en un solo cobro. Con la gestión pagada es elegible; sin pagarla, no.
3. Se aplica la misma fecha límite que a las hojas (A.8).
4. **Nivelarse** es pagar las semanas que faltan, a la tarifa de la frecuencia, en un solo recibo (parte B). Se admiten también semanas de gestiones anteriores, sin límite de años: hoy la base las rechaza.
5. **No bloquea la venta:** la frase condiciona el Canastón, no seguir pagando. El bloqueo de la primera compra sigue siendo solo de las hojas.
6. De una gestión que el sistema no cubrió entera no se sabe qué semanas se pagaron antes. La pantalla lo avisa al cobrar semanas de esa gestión, y la elegibilidad muestra «sin datos», no un faltante inventado.
7. La hoja de ruta mantiene 48, o 52 con cero hojas: lo dijeron la contadora el 17-dic y el CEO el 21-dic.

**Interpretado, por confirmar el 22-dic:** que la volqueta sigue pagando una vez al año; que no hay bloqueo para ellas.

## Verificación

- Radiomóvil con 48, 47 y 0 semanas, con pago después de la fecha límite y con una gestión sin cubrir; volqueta pagada, sin pagar y anulada; semanas de una gestión anterior y de la actual en un mismo recibo.

- pgTAP: debe dos y tres gestiones; orden; hueco sin datos en el medio; 0, 26, 40 y 48 hojas; anulaciones; hojas previas antiguas; Canastón con nivelación tardía, con y sin fecha límite.
- pgTAP: una, cuatro y 53 semanas en un recibo; cruce de gestión; una semana ya pagada rechaza todo; anular libera todas; reintento con la misma clave y otro orden.
- Concurrencia: dos cajas cobran semanas que se superponen; nivelar y vender a la vez.
- Mutación: volver a mirar solo G−1, y quitar la unicidad por semana, hacen fallar una prueba.
- Navegador: cobrar cuatro frecuencias y ver un recibo; vehículo con dos gestiones pendientes.
