# Plan: un recibo por cobro y la hoja de ruta aparte (AUX-07, SIS-143)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Origen | CEO, 21-dic: «son 2 cosas, la hoja y el recibo. El recibo puede ser en uno. La hoja solo cuando trabajan les da, para no desperdiciar» |
| Rama | `feat/recibo-unico`, después de integrar la nivelación |
| Límite | Antes del 28-dic |

## Qué cambia

1. Cada cobro de ventanilla imprime **un RECIBO-COBRO** por el total: hojas de la semana, semanas atrasadas y nivelación, una línea por cada cosa, con las semanas que paga.
2. La **hoja de ruta** se imprime aparte, una por semana, solo para la semana actual o la siguiente. Nunca para semanas pasadas.
3. El **ahorro** sigue en su propio recibo (contadora, 17-dic).
4. Las frecuencias ya salen en un solo recibo: no cambian.
5. En Configuración, «Imprimir la hoja de ruta»: encendido al arrancar. Se apaga cuando QUIVO CONTROL la reemplace; el cobro y el recibo siguen igual.

## Diseño

- Es un cambio de **impresión**, no de registro. Cada hoja sigue siendo una operación con su número HR, y se puede anular por separado. El recibo es la vista del grupo (`grupo_id`) y cita esos números; no abre una serie nueva ni duplica el ingreso.
- Si se anula una parte del grupo, la reimpresión marca esa línea como anulada y muestra el total vigente.
- La reimpresión permite elegir recibo, hoja o los dos, siempre como COPIA.
- El interruptor es una columna en `app.impresion`. No se construye ninguna conexión con QUIVO CONTROL.

## Por confirmar con la contadora

- Formato del recibo: se usa el mismo RECIBO-COBRO de ahorro y frecuencias.

## Verificación

- pgTAP: líneas y total del grupo, con una hoja, varias, atrasadas y nivelación; parte anulada; otra organización.
- Navegador: impresión de cada caso, con el interruptor encendido y apagado; 53 semanas en una hoja; reimpresión.

## Cómo se construye (23-dic)

Tarea técnica: AUX-08 (SIS-163). Corrige el diseño de arriba donde se contradicen.

1. **Dos impresiones, no una.** La hoja va sobre formulario preimpreso y el recibo sobre papel blanco: en un mismo trabajo de impresión saldrían en el papel equivocado. Después de cobrar hay dos botones: «Imprimir recibo» (el principal) e «Imprimir hoja de ruta» (solo si hay hoja para trabajar). El ahorro sale con el recibo, en su propia página.
2. **El recibo se arma en el cliente** a partir de lo que `imprimir_recibos` ya devuelve para el grupo: una función pura en `src/lib/impresion.ts`, con pruebas. No hay serie nueva, ni operación nueva, ni cambio en el asiento.
3. **Una línea por cosa cobrada:** hojas (con sus semanas), semanas atrasadas, nivelación de cada gestión, frecuencias. Cada línea cita sus números de recibo. El recibo lleva como número el rango o la lista de esos números.
4. **Parte anulada:** su línea sale marcada «ANULADO» y no suma; el total es el vigente. Si todo está anulado, el sello ANULADO cubre el recibo.
5. **Reimprimir** ofrece recibo u hoja, siempre como COPIA, y el recibo es siempre el del cobro completo aunque se pida desde una de sus partes.
6. **Interruptor** «Imprimir la hoja de ruta» en Configuración, encendido por defecto; lo cambian administrador y contadora, y queda en la bitácora. Apagado, desaparece el botón de la hoja; el cobro y el recibo no cambian. Va en la tabla de ajustes de la organización, no en `app.impresion`, que es el registro de impresiones.
7. **Queda fuera:** cobrar multas y cuotas en el mismo cobro de ventanilla. Hoy se cobran en «Otros ingresos», con su recibo. El recibo admite cualquier línea, así que no hará falta rehacerlo.

Migración `20270123100000`, prueba 150.
