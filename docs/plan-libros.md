# Plan: Libro Diario, Libro Mayor y Sumas y Saldos (CTB-06)

| | |
|---|---|
| Fecha | 21-dic-2026 |
| Historia | CTB-06 (5 puntos, SIS-49) |
| Rama | `feat/ctb-06-libros` |
| Base | `app.asiento` y `app.asiento_linea` ([`plan-motor-contable.md`](plan-motor-contable.md)). Presentación: la de los reportes diarios ([`plan-reportes.md`](plan-reportes.md)) |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

> Los libros cambiaron el 24-dic (formato del CEO, REP-08 y REP-09) y el 25-dic (V3 del CEO). Donde este plan diga otra cosa, valen [«Cómo quedó la V3»](#cómo-quedó-la-v3-rep-10-rep-11-y-rep-12-25-dic) y [`plan-28-dic.md`](plan-28-dic.md).

## Objetivo

La contadora revisa los tres libros por periodo, cuenta y fondo, los imprime y los baja a Excel. Los tres salen de las mismas líneas: si un total no coincide entre ellos, es un error del sistema.

## Los libros

| Libro | Contenido | Filtros | Tope |
|---|---|---|---|
| Diario | Asientos por fecha y número: tipo, glosa, recibo de origen, y sus líneas (código, cuenta, fondo, persona, Debe, Haber, dólares y tasa si los hay) | Periodo, cuenta, fondo | 31 días |
| Mayor | Una cuenta: saldo anterior, movimientos con saldo corrido y saldo final | Cuenta imputable (obligatoria), periodo, fondo | 366 días |
| Sumas y Saldos | Por cuenta: saldo anterior, sumas Debe y Haber del periodo, saldo deudor o acreedor. Subtotales por nivel del plan | Periodo, fondo, nivel (1 a 5) | 366 días |

## Decisiones

1. **Solo lectura.** Tres funciones `jsonb` en `public` (más `libro_opciones`, decisión 13), `SECURITY DEFINER`, para CON y ADM, sobre `app.asiento_linea`. Sin tablas nuevas. El periodo se valida con `app.periodo_reporte`, que ya existe.
2. **Los totales los suma la base**, no la pantalla ni el Excel.
3. **Filtrar el Diario por cuenta o fondo muestra el asiento entero** y marca las líneas que cumplen: medio asiento no se entiende y no cuadra.
4. **Con filtro de fondo, el Mayor y las Sumas toman solo esas líneas.** Ahí Debe y Haber pueden no coincidir, y la hoja lo dice. Sin filtro, si no coinciden, la hoja muestra un aviso de error visible.
5. **El saldo se muestra según la naturaleza de la cuenta** (deudora o acreedora). Un saldo contrario a su naturaleza sale marcado, no escondido.
6. **Las reversiones se ven** como asientos propios que dicen a cuál anulan. El asiento original dice por cuál fue revertido. Nada se oculta ni se compensa.
7. **Asientos por fecha y después por número.** El número es el orden de registro.
8. **Operaciones sin asiento.** Si hay pendientes de contabilizar con fecha hasta el final del periodo, la hoja avisa cuántas son, y el aviso sale también impreso y en el Excel: el libro está incompleto. CON y ADM pueden contabilizarlas desde ahí con la función que ya existe, y ver el motivo de las que no pasan.
9. **La cuenta se identifica por su id**, no por su código: al cambiar de versión del plan, el mismo código puede ser otra cuenta.
10. **Dólares:** los libros están en bolivianos. El importe en dólares y la tasa son datos de la línea y nunca se suman con los bolivianos.
11. **Navegación:** menú «Contabilidad» (CON y ADM). Desde Sumas y Saldos, la cuenta abre su Mayor con el mismo periodo; desde el Mayor, el número abre el Diario de ese día.
12. **Se reutiliza** lo de `/reportes`: hoja, cabecera, `imprimirComo("reporte")`, estilos `.rep-*` y `write-excel-file`. Lo común se extrae solo si queda más corto que duplicarlo.

## Decisiones tomadas al construir

13. **Cuarta función, `libro_opciones()`**: devuelve las cuentas imputables por plan y los fondos para los selectores. `v_cuentas` pasa las 1000 filas que corta PostgREST en cuanto hay tres versiones del plan.
14. **Sumas y Saldos**: cada saldo cae en la columna Deudor o Acreedor según su signo; el contrario a la naturaleza de la cuenta va marcado («contr.»). Los totales se suman solo sobre cuentas imputables y no cambian con el nivel; los renglones de nivel superior son saldos netos de sus hijas. Un periodo que cruza dos versiones del plan lleva un encabezado por plan.
15. **Filtro de cuenta y fondo a la vez** en el Diario se aplica a la misma línea (la línea de esa cuenta *y* de ese fondo).
16. **Mayor**: saldo con signo según la naturaleza (negativo = contrario). Una reversión se muestra aunque caiga fuera del periodo: «Anulado por el asiento N» aparece siempre.
17. **Periodo por defecto**: el mes en curso. Atajos Hoy, Ayer, Este mes y, en Mayor y Sumas, Este año (el Diario topa en 31 días).
18. **Selector de cuenta**: `<select>` con `<optgroup>` por plan. Los tres libros son horizontales y llevan «Hoja N de M» al imprimir (`@page lib-h`); en el Diario un asiento no se parte entre hojas.
19. **Tope de pantalla en la base** (`p_tope`, la página pasa 15 000): si las filas por pintar pasan el tope, `libro_diario` y `libro_mayor` devuelven totales, saldos, cuántas filas eran (`filas`), `excede: true` y los avisos, sin armar las filas. La pantalla no pinta la hoja ni ofrece imprimir y manda a acortar o bajar el Excel, que no pasa tope. Motivo: 50 mil movimientos tardan 33 s en pintarse en el navegador. `p_tope < 1` es error.
20. **URL**: `/contabilidad?l=diario|mayor|sumas&desde&hasta&cuenta&fondo&nivel&detalle=1`; Excel en `/contabilidad/excel` con los mismos parámetros. Solo se validan los parámetros que el libro usa (`?l=mayor&nivel=9` no falla; `cuenta` no aplica a Sumas; `detalle` solo al Diario). Cuenta y fondo se validan como uuid antes de llegar a la base.
21. **Líneas agrupadas (volumen real: una hoja = caja + 5 líneas de la misma cuenta de ingreso, una por fondo)**. El Mayor sin filtro de fondo trae un movimiento por asiento, lado, persona, tipo de cambio y glosa, con los importes sumados; la columna Fondo dice el código o «N fondos». Con fondo, solo las líneas de ese fondo. El Diario agrupa igual las líneas de la misma cuenta dentro del asiento, salvo con «Detallar fondos» (`p_detalle`, URL `detalle=1`, también en el Excel) o con un fondo elegido, que siempre detalla. Debe y Haber totales son los mismos en ambos modos (prueba pgTAP).
22. **Recibos anulados antes de contabilizarse**: ni el recibo ni su anulación tienen asiento, y no son «pendientes». `pendientes.anuladas` cuenta cada par cuyo tramo (de la fecha del original a la de su anulación) se solapa con el periodo: `o.fecha <= hasta and r.fecha >= desde`. Así sale también si el original o la anulación caen fuera y si el par **rodea** el periodo (cobro el 3, anulado el 28, libro del 14 al 20: la caja suma el original y el Mayor no). Se muestra como nota (pantalla, papel y Excel), no como error y sin ofrecer contabilizar; el texto no menciona el periodo.
23. **Excel igual a la hoja impresa**: organización, «Importes en bolivianos (Bs)», filtros y avisos (`lineasFiltro` es la misma función en pantalla y Excel); el Diario lleva la glosa de la línea; Sumas con nivel menor que 5 lleva la nota de saldo neto. El saldo inicial dice «Saldo antes del dd/mm».
24. **Cambio de libro**: al pasar a un libro con tope de días menor no se arrastra un periodo que no cabe (abre en su periodo por defecto); con fecha inválida el formulario conserva lo escrito; el `<form>` lleva `key` con todos sus valores para que el navegador no muestre un filtro que la hoja no aplica.
25. **Error 57014 (corte por tiempo)** en la página y en el Excel: «El periodo es demasiado grande para generarlo de una vez. Acórtalo e intenta de nuevo.»
26. **`contabilizarTodo`** (compartido con Configuración): si un lote falla después de otros que guardaron devuelve lo hecho más `fallo` (la acción responde ok y se refresca); si un lote no procesa nada con pendientes que quedan, devuelve `ocupadas: "todas"` (las tiene otra sesión: no se manda a corregir un motivo); si procesa menos de `min(pendientes que había, lote)`, `ocupadas: "algunas"` (caso mixto: el texto menciona las dos cosas). `textoResumen` arma el mensaje, con una sola instrucción por caso, para Libros y Configuración; `activarPlan` dice cuántos cobros quedan sin asiento.
27. **Fondo de un renglón agrupado**: el código si es uno; «N fondos» si son varios; una línea sin fondo no cuenta como fondo, se dice aparte («F1 y sin fondo», «2 fondos y sin fondo»).
28. **Tope superado**: la página muestra igual los avisos (pendientes con su botón, anuladas, descuadre) porque vienen con los totales. El botón dice «Contabilizar todas las pendientes» porque no se limita al periodo.

## Medido en local (carga real, Postgres 17)

Un año: 27 000 hojas de 6 líneas (caja + 5 fondos, con `operacion_id`) y 23 000 operaciones de 2 líneas: 50 000 operaciones, 208 032 líneas, 50 008 asientos. Medido como `authenticated`, con `::text` incluido.

| Consulta | Antes del cambio | Ahora | Tamaño |
|---|---|---|---|
| Mayor de la cuenta de ingreso, año (≈50 000 movimientos) | **cortado a los 8 s (57014)** | 2,07 s | 11,8 MB |
| Mayor de la caja, año | 2,8 s | 2,10 s | 10,8 MB |
| Mayor de la cuenta de ingreso con fondo, año | | 1,92 s | 11,8 MB |
| Mayor con `p_tope` 15 000 (lo que pide la página) | | 0,52 s | 463 bytes |
| Diario 31 días agrupado (4 254 asientos) | | 0,37–0,77 s | 2,2 MB |
| Diario 31 días detallado | | 0,58 s | 3,7 MB |
| Sumas, año | | 0,12–0,14 s | |

Meta de menos de 2,5 s en el año: cumplida sin `json_*` ni sustituir `app.recibo_texto` (probado, no hacía falta; `jsonb_strip_nulls` sobre todo el documento cuesta poco y reduce el tamaño, se queda). Cuidado al medir: referenciar una función stable dos veces en la misma subconsulta la ejecuta dos veces.

De punta a punta (HTTP, `next start`): página del Mayor anual 0,5–0,7 s (mensaje de tope); Diario de un mes agrupado 8 652 filas 2,9 s en el navegador (8 MB de HTML); **Excel del Mayor anual 4,2–4,9 s y 2,4–2,6 MB**; Excel del Diario de un mes 0,6 s (0,26 MB; 0,9 s detallado). Con el tope anterior (sin agrupar), el Mayor de 4 mil filas tardaba 2,7 s en pintarse y el de 50 mil 33 s.

**Límite de Vercel**: «Function responses are limited to 4.5 MB, except for streamed responses» (https://vercel.com/docs/functions/limitations#response-body-size, consultada el 21/12/2026; supera → 500 `FUNCTION_RESPONSE_PAYLOAD_TOO_LARGE`). El Excel anual medido (2,6 MB) cabe, con un margen de 1,7 veces: unos 85 mil movimientos anuales en una sola cuenta lo pasarían. No se implementó nada. Si se acerca: (1) devolver el `.xlsx` por stream (el documento dice que no cuenta), o (2) partir el Mayor por trimestres. Falta medir en un despliegue real (tamaño y tiempo de la función en Vercel).

No se agregó ningún índice: las consultas usan los existentes.

## Pasos

1. Migración `20261231100000_libros.sql`: `libro_diario`, `libro_mayor` y `sumas_y_saldos`.
2. pgTAP `112_libros.test.sql` (el 111 lo usa la rama de nivelación).
3. Pantalla `/contabilidad`, entrada de menú, impresión y ruta de Excel.
4. Datos de demostración, solo si los actuales no generan asientos.

## Verificación

- Suma del Debe del Diario = suma del Debe de Sumas y Saldos = suma de los Mayores, para el mismo periodo.
- Saldo del Mayor de la cuenta de cada caja = saldo de esa caja en `/caja`, sin operaciones pendientes.
- Subtotales: cada nivel es la suma de sus hijas.
- Reversión el mismo día, otro día del periodo y fuera del periodo.
- Los casos de `docs/plan-cuentas-modelo/asientos_guia.csv` que el motor pueda registrar hoy: los importes por cuenta coinciden.
- Un año con 100 mil líneas en local: tiempos medidos, sin perder filas.
- Otra organización y rol AUX: sin acceso.
- Navegador a 1366 y 390, PDF de varias hojas y Excel abierto con LibreOffice.

## Cómo quedó la V3 (REP-10, REP-11 y REP-12, 25-dic)

Pedido: [`fuentes/especificacion-libros-ceo-v3.md`](fuentes/especificacion-libros-ceo-v3.md). Qué ya estaba y qué se resolvió distinto: [`fuentes/respuestas-ceo-2026-12-23-grupo.md`](fuentes/respuestas-ceo-2026-12-23-grupo.md). Migración `20270206950000_libros_v3.sql`, prueba 197.

1. **Niveles:** Clase, Grupo, Subgrupo, Familia y Cuenta (1, 2, 3, 5 y 7 dígitos). La subcuenta es la persona y su vehículo; se abre con «Subcuentas» y no es un sexto nivel del plan.
2. **Subtotales sin compensar:** un agrupador suma por separado las seis columnas de sus cuentas de movimiento. Reemplaza el saldo neto de la decisión 14. En una cuenta de movimiento hay un solo saldo, el de su Mayor; no se abre por persona, porque Mayor y Sumas dejarían de coincidir.
3. **`p_todas`** en `sumas_y_saldos` incluye las cuentas sin saldo ni movimientos. La función cambió de firma: la llamada vieja con cuatro parámetros con nombre sigue sirviendo, pero la web nueva necesita la migración. **Migrar antes de publicar.**
4. **«Sin fondo»** en Mayor, Subcuentas y Sumas: la base lo recibe como el uuid cero (`app.libro_fondo`); en la dirección es `fondo=sin`.
5. **Buscar en el Mayor** esconde filas y no recalcula. El Excel lleva siempre todos los movimientos y lo dice.
6. **Excel:** Diario, Mayor y Sumas llevan la hoja formal y otra de datos, con títulos en la primera fila e importes numéricos; Subcuentas, solo la formal. El Mayor con más de 20.000 movimientos va sin la de datos y lo dice: con 50.000, las dos hojas pedían unos 700 MB de memoria. Al imprimir desde Excel, cada hoja entra a lo ancho de la página.
7. **Colores:** pantalla y papel, bloque `--lib-*` de `globals.css`; Excel, `COLORES` de `libros-excel.ts`. Se cambian juntos (RSK-05).
