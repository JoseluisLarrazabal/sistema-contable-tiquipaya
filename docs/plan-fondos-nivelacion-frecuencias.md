# Plan: reparto por fondo, nivelación y frecuencias

> **Frecuencias y nivelación superadas el 21-dic:** ya no hay pago anual de volqueta; todas las modalidades pagan por semana. Vale [`plan-nivelacion-frecuencias-2.md`](plan-nivelacion-frecuencias-2.md).

| | |
|---|---|
| Fecha | 18-dic-2026 |
| Bloque | 19–20 dic de [`plan-28-dic.md`](plan-28-dic.md) |
| Issues | CC-01, KAR-03, AUX-02 |
| Origen | Plan de cuentas V1.0 (pág. 23) y respuestas de la contadora del 17-dic (entregas 01 y 02) |

Son tres PR: **A** reparto por fondo (base de datos), **B** nivelación y frecuencias (base de datos, después del calendario) y **C** pantallas y recibo.

## A. Reparto por fondo

Una hoja de Bs 90 se registra como un solo ingreso y se reparte entre varios fondos (57/18/3/6/6).

1. El reparto vive en la **línea de la regla contable**, que ya tiene vigencia. Tabla `app.regla_linea_fondo (org_id, regla_linea_id, centro_costo_id, importe)`, con importes fijos por unidad.
2. `guardar_regla` acepta `fondos: [{fondo, importe}]` en una línea. Excluye `fondo: true` y solo vale con `importe: total` y reglas en Bs.
3. `generar_asiento` crea una línea por fondo, con la misma cuenta y el importe × cantidad. La suma tiene que ser igual al importe de la línea; si no, el asiento no se genera y la operación queda pendiente con un motivo claro. No se reescala en silencio: si cambia la tarifa, la contadora carga un reparto nuevo con la misma fecha.
4. El reparto de la regla manda sobre el fondo por defecto del concepto.
5. `v_reglas` muestra el reparto.
6. Una versión de regla ya usada se puede **revisar** en su misma fecha: la vieja queda intacta y marcada (`regla_contable.reemplazada_en`), y los asientos hechos siguen apuntando a ella. Los cobros pendientes y los nuevos usan la revisión. Así un reparto mal cargado siempre se puede corregir, y el cobro nunca se frena.
7. No se puede repartir a un fondo cerrado o que todavía no rige, ni cerrar un fondo mientras una regla le reparte después de esa fecha: primero se crea una versión de la regla sin ese fondo.
8. La cantidad de una línea con reparto tiene que ser entera.

**Cómo corregir cobros pendientes por un reparto que no suma:** revisar la regla con el importe que tenían esos cobros, llamar a `contabilizar_pendientes` y, si el precio actual es otro, volver a revisar o crear una versión con el reparto actual. La revisión rige también para los cobros nuevos mientras no se cambie.

Un reparto solo vale para conceptos con tarifa, no para los de importe libre (egresos, traspasos).

Menores registrados de la revisión, sin corregir: marcar una versión como reemplazada sin crear la nueva solo es posible por SQL directo como dueño de la base; una prueba de `95_operaciones` usa la misma cuenta en las dos versiones; `v_sf` sobra en `generar_asiento`.

Pendiente para CFG-01b: guardar la tarifa y el reparto de la hoja en un solo paso, para que no puedan sumar distinto.

## B. Nivelación y frecuencias

**Tabla única** `app.kardex_cobro`: operación (clave), vehículo, tipo (`nivelacion`, `frecuencia_semanal`, `frecuencia_anual`), gestión, semana (nula si no aplica), cantidad y `anulada_por`. La escribe solo el trigger de líneas, igual que `kardex_hoja`. Un índice único parcial impide dos frecuencias vivas del mismo vehículo, gestión y semana (o gestión, si es anual). Anular libera.

**Usos de concepto nuevos:** `nivelacion`, `frecuencia_semanal` y `frecuencia_anual`, además de `hoja` y `ahorro`. Todos con tarifa.

**Nivelación**
1. Hojas de un vehículo en una gestión = hojas vivas en `kardex_hoja` + nivelaciones vivas + hojas previas cargadas.
2. `app.hoja_previa` guarda, por vehículo y gestión, las hojas compradas en el sistema anterior, o una exención con motivo (vehículo nuevo). La carga CON y queda auditada.
3. Faltante: si el total sin nivelación es 0, se exigen 52; si no, 48. Los mínimos no van fijos en el código: salen de `parametro_gestion`, con 48 y 52 por defecto.
4. `cobrar_hojas` rechaza la primera hoja de una gestión si la anterior tiene faltante, y dice cuánto falta. Sin datos de la gestión anterior, pide que la contadora cargue las hojas previas. Un vehículo dado de alta después del fin de la gestión anterior no se bloquea, salvo en la primera gestión del sistema, donde el dato se exige siempre.
5. `nivelar_hojas(clave, vehículo, gestión, total esperado)` cobra el faltante completo en un solo recibo con cantidad N. No admite pagos parciales.
6. No crea cuenta por cobrar ni asiento por el faltante.
7. Solo vehículos con modalidad `hoja_ruta` o `camioneta`.
8. Lo comprado, lo previo y lo nivelado no pasan de 52 por gestión.
9. No se anula una nivelación, ni una hoja de G, si deja a G con faltante y el vehículo ya compró hojas de G+1. Primero se anulan esas.
10. Dar de baja un vehículo y registrarlo de nuevo con la misma placa no lo exime: queda «sin datos» hasta que la contadora cargue lo que corresponde. Salvo una gestión anterior al sistema (25-dic): el alta nueva no arrastra la deuda que se hubiera cargado a la baja; hay que cargarla otra vez.

**Frecuencias**
1. `cobrar_frecuencias(clave, vehículo, lunes[], total esperado)` para radiomóviles: una operación por semana, con el mismo calendario y las mismas semanas cobrables que las hojas. Sin bloqueo de nivelación.
2. `cobrar_frecuencia_anual(clave, vehículo, gestión, total esperado)` para volquetas: un pago por gestión; se ofrece el año en curso y el siguiente.
3. La modalidad del vehículo decide qué se cobra. Cobrar una hoja a un radiomóvil o una frecuencia a una hoja de ruta se rechaza.
4. `frecuencias_pendientes()`: radiomóviles con semanas sin pagar del año en curso.
5. El calendario de una gestión no se mueve si ya hay frecuencias semanales cobradas en ella.

Comparten con `cobrar_hojas` la idempotencia por clave, el orden de bloqueos y el candado del calendario.

## C. Pantallas

- `/cobrar` muestra lo que corresponde a la modalidad del vehículo: hojas, frecuencia semanal o frecuencia anual. Si falta nivelar, muestra el faltante y el botón para cobrarlo antes que las hojas.
- Carga de hojas previas en la ficha del vehículo, solo CON.
- Lista de frecuencias pendientes de la semana.
- Recibo genérico para las series sin formulario propio (COM-01).

Decisiones de las pantallas (rama `feat/kar-03-pantallas-nivelacion`):

1. `/cobrar` lee `cobro_vehiculo` (reemplaza a `semanas_vehiculo`) y un solo Server Action `cobrar` llama a la función de la base que corresponde (`cobrar_hojas`, `cobrar_frecuencias`, `cobrar_frecuencia_anual`, `nivelar_hojas`). El ahorro solo existe con hojas. La pantalla no calcula la nivelación: usa el total del servidor.
2. Nivelación que bloquea (`falta`) o `sin_datos`: `bloquea` afecta solo a las semanas de una gestión POSTERIOR a `nivelacion.gestion` (con la 52 de 2026 y `gestion=2026`, la 52 se vende y la 1 de 2027 no; con `gestion=2025` se bloquea todo 2026). Las bloqueadas se ven apagadas, con nombre accesible que dice por qué, y ni clic, ni P, ni la selección inicial las eligen. El panel pasa a cobrar la nivelación solo si no queda ninguna semana vendible (o si la persona pulsa «Cobrar nivelación»); si queda alguna, el modo es hojas y la nivelación se ofrece con su botón (con «Volver a las hojas»). Tras cobrar, «Seguir con las hojas» recarga el vehículo. Si falta pero no bloquea, solo informa y ofrece «Cobrar nivelación» (y «Volver a las hojas»). `sin_datos`: explica que Contabilidad carga las hojas; CON ve el enlace a la ficha, AUX y ADM «Avisa a Contabilidad». Con la baja, sin titular o sin tarifa manda el `motivo` y la nivelación no se muestra.
3. Reintentos: la clave se conserva y en «pendiente» se reenvía exactamente lo guardado en el primer envío (`cobroAEnviar`, en `src/lib/cobro-envio.ts`), y el efectivo se valida solo contra el total de lo enviado, sin pasar por lo releído. Mientras manda lo enviado, el total, el vuelto, las líneas (con su precio) y el botón salen de lo enviado (`lineasDeEnvio`). Con un envío en vuelo o sin respuesta toda relectura es «pendiente»: no toca selección, clave ni `carga` (incluidos el montaje al volver a la pantalla y anular). Un rechazo tras un envío sin respuesta deja la pantalla en «pendiente» (consulta primero) en vez de volver a edición. No se guarda el envío pendiente en `sessionStorage`: recargar la pestaña en ese estado no lo recupera (igual que antes para las hojas).
4. Hojas previas: sección en la ficha del vehículo, solo CON (`guardar_hojas_previas` exige CON; ADM no) y solo hoja de ruta y camioneta. La lectura es la vista `v_hojas_previas` (migración 20261230100000, con RLS de la tabla). Los errores de la base se muestran tal cual (por ejemplo, «ya compró hojas de la gestión siguiente»).
5. Frecuencias pendientes: `/cobrar/frecuencias`, con enlace desde la cabecera de «Vehículo» en `/cobrar`. Un clic en la fila (no en el enlace ni con modificador) abre `/cobrar?v=<vehículo>&q=<placa o titular>` con el vehículo ya elegido (la búsqueda no conoce el código del vehículo). La llegada manda sobre la URL de ese momento y la limpia al terminar (así Atrás no la repite); se cancela con la primera edición, elección o «Nuevo cobro» de la cajera; guarda las filas antes de elegir (avisos de homónimos y otros vehículos) y, si falla o el vehículo no aparece, dice que se busque a mano. Con un cobro sin confirmar manda ese cobro (ref en `Buscador` que `Cobro` escribe y no se limpia al ocultarse la pantalla) y se explica por qué no cambió el vehículo; el enlace «Frecuencias pendientes» se deshabilita mientras tanto. La lista se lee por páginas de 1000 (PostgREST corta en `max_rows`).
6. Recibo: el recibo genérico de ingreso ya dice concepto, cantidad × precio, periodo (semana y gestión, o gestión) y placa; no hizo falta cambiarlo. «Últimos cobros» y «Anular» ya incluían estos cobros (filtran por clave `cobro:`). «Reimprimir» no: `recibos_de_grupo` solo devolvía HR y AH; la migración 20261230100000 la redefine para los mismos recibos que acepta `imprimir_recibos` (lo decide la fila de `kardex_cobro`, no el uso actual del concepto, que puede cambiar después de la venta), sin anulaciones.
7. Un precio no se puede cambiar el mismo día en que ya hubo ventas del concepto (`guardar_tarifa`: «el cambio puede empezar mañana»), así que el cambio de precio entre un envío perdido y su reintento solo ocurre al cruzar de día; se probó en el navegador simulándolo con un UPDATE directo a la tarifa de la base local.

## Supuestos, por confirmar con la contadora

| Supuesto | Si cambia |
|---|---|
| La nivelación sale en un recibo con cantidad N, no en N hojas | Se emite una operación por hoja |
| La nivelación usa la tarifa vigente de su concepto | Se ajusta la tarifa |
| La frecuencia de la volqueta corresponde al año en que se paga | El cajero elige el año |
| Taxis y minibuses siguen sin cobro hasta conocer su régimen | Se agrega una modalidad |
| Las camionetas se cobran como hoja de ruta | Se cambia la modalidad permitida |
| Un radiomóvil que entra a mitad de año figura debiendo todo el año en la lista (solo informa) | Se cuenta desde la semana de ingreso |

## Verificación

- pgTAP por regla, incluidos los bordes: 47, 48 y 0 hojas; sin datos; exento; anular y volver a cobrar; primera hoja de 2027 el 28-dic-2026; reparto que no suma.
- Concurrencia: dos cobros de la misma frecuencia; nivelar y vender a la vez.
- Mutación: quitar el bloqueo, el índice único o la comprobación de la suma hace fallar una prueba.
