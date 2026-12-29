# Formatos de impresión (COM-01, AUX-06, NUM-02)

Fuente: PDF de ejemplo que entregó la contadora (carpeta de fuentes ignorada, `Tipos de reportes…/`). Las posiciones salen de `pdftotext -bbox` sobre esos PDF. Unidades: puntos (1/72 in), origen arriba a la izquierda, hoja **carta 612 × 792 pt**. `x`/`y` = esquina superior izquierda del texto; tamaño = alto aproximado de la caja de texto. Los datos de ejemplo de este documento son **ficticios**.

Decisión del CTO (10-dic): estos tres formatos (hoja de ruta, recibo de ahorro, venta de materiales) se mantienen con sus mismos campos, orden y textos.

## 1. Hoja de ruta (serie HR): impresión sobre formulario preimpreso

Solo se imprimen los **datos**; el formulario (logo, rótulos, casillas) ya viene impreso. Por eso las posiciones importan y se calibran contra el formulario en blanco (pedido a la contadora el 14-dic, **sin respuesta aún**). Una hoja = un recibo HR = una semana. **Papel (CTO, 29-dic): oficio.** El sistema no declara el tamaño: usa el elegido en la impresora de hojas, y las posiciones se miden desde el borde superior izquierdo, así que no cambian.

**Letra (CTO, 29-dic): 2 pt más en cada dato** que las medidas de estas tablas (de 9 a 13 pt). Cada dato queda sobre su mismo renglón y crece hacia arriba. Un nombre de más de 33 a 35 letras crece menos, para no pisar la hora ni salir de la hoja.

Cuerpo (texto horizontal):

| Campo | Ejemplo | x | y | Tamaño | Peso |
|---|---|---|---|---|---|
| Línea del vehículo | 120 | 62 | 47 | 11 | negrita |
| Nombre del titular | PEREZ QUISPE JUAN | 200 | 27 | 7 | negrita |
| Placa | 1234 ABC | 212 | 47 | 8 | negrita (serif) |
| Día | 03 | 213 | 60 | 8 | negrita |
| Mes | 11 | 254 | 60 | 8 | negrita |
| Año | 2026 | 304 | 60 | 8 | negrita |
| Importe | 90 Bs. | 327 | 37 | 9 | negrita |
| Hora | 14:14 | 428 | 27 | 7 | normal |
| Número HR | 18705 | 434 | 42 | 11 | negrita |
| Semana | 45 | 535 | 42 | 11 | negrita |

Talón (texto girado 90° en sentido antihorario; se lee de abajo hacia arriba; `x`,`y` = caja ya girada):

| Campo | Ejemplo | x | y (de–a) | Tamaño |
|---|---|---|---|---|
| Línea | 120 | 127 | 239–258 | 11 |
| Importe con decimales (sin girar) | 90.00 | 193 | 101 | 8 (serif) |
| Número HR | 18705 | 241 | 184–218 | 11 |
| Semana | 45 | 241 | 128–141 | 11 |
| Nombre del titular | PEREZ QUISPE JUAN | 270 | 124–230 | 7 |
| Importe | 90 Bs | 306 | 125–151 | 9 |
| Placa | 1234 ABC | 318 | 193–230 | 8 |
| Año | 2026 | 341 | 118–137 | 8 |
| Mes | 11 | 341 | 190–199 | 8 |
| Día | 03 | 341 | 228–238 | 8 |
| Hora | 14:14 | 352 | 88–109 | 7 |

Desde AUX-08 la hoja se imprime aparte del recibo, con su propio botón, y se puede apagar en Configuración.

## 1.b Recibo del cobro: recibo completo

Un solo RECIBO-COBRO por cobro de ventanilla (hojas, semanas atrasadas, nivelación, frecuencias y, desde el 29-dic, el ahorro cobrado con ellas). Desde Cobrar sale siempre en rollo de 80 mm. En carta, con la cabecera del recibo de ahorro y una tabla que crece con las líneas. Detalle en [`plan-recibo-unico.md`](plan-recibo-unico.md).

## 2. Recibo de ahorro (serie AH): recibo completo

Se imprime todo: logo del Sindicato arriba a la izquierda, título «RECIBO-COBRO» al centro, recuadro «RECIBO N°» a la derecha. Carta, mitad superior (≈ 0–220 pt).

| Elemento | Ejemplo | x | y |
|---|---|---|---|
| Logo | (imagen del Sindicato; configurable, no versionada) | 66 | 12 (≈ 200 × 120 pt) |
| Título | RECIBO-COBRO | 229 | 59 |
| Recuadro «RECIBO N°» + número | 15904 | 395 / 450 | 43–52 |
| «Semana» + número | 45 | 438 / 480 | 77 |
| «Lugar y Fecha :» + lugar y fecha larga | Tiquipaya, 03 de noviembre de 2026 | 50 / 132 | 101 |
| Hora + «Linea:» + línea | 14:14 · 120 | 390 / 420 / 450 | 95 |
| «Señor(es) :» + titular | PEREZ QUISPE JUAN | 50 / 132 | 113–120 |
| «Placa» + placa | 1234 ABC | 420 / 450 | 113 |
| Encabezado de tabla | Codigo · Descripciòn · Canti · P.Unit · Importe Bs. | 35 · 126 · 402 · 462 · 516 | 136 |
| Fila | 40000 · APORTE DE AHORRO AFILIADO · 1.00 · 10.00 · 10.00 | 30 · 108 · 410 · 488 · 554 | 152 |
| Línea de detalle (categoría del socio) | TITULAR ( SIN SEGURO ) | 108 | 163 |
| «Son:» + monto en letras | DIEZ 00/100 Bs | 35 / 60 | 198–206 |
| T. PARCIAL + importe | 10.00 | 428 / 560 | 198 |
| TOTAL + importe | 10.00 | 428 / 558 | 217 |

Recuadros con borde fino: cabecera (lugar, señor, línea, placa) y tabla con columnas separadas por líneas verticales. Fuente sans, 7–9 pt; título 11 pt.

## 3. Venta de materiales (serie MV)

Mismo estilo que el recibo de ahorro, con varias filas de ítems. Se detalla cuando se implemente AUX-04/INV-02.

## 4. Rollo de 80 mm (Epson TM-T20IV-L)

- Cabezal de 72 mm a 203 dpi (576 puntos), solo negro. El recibo usa 70 mm: 1 mm libre a cada lado para que un desvío del rollo no corte letras. Letra de 10 pt con trazo de 0,2 pt, porque la normal sale tenue; emblema de 20 mm sin grises.
- El recibo no declara alto: va arriba en la hoja de la impresora, sin márgenes, y el controlador recorta el blanco y corta. Si se le declara un alto, Chrome lo centra en la hoja y llena el hueco con la fecha, la dirección y «1/1». Un cobro mide unos 92 mm; pasada la hoja de 300 mm, sigue en otro papel.
- **Linux:** controlador oficial de Epson, «TM Series Printer Driver for Linux» 3.0.0 (`tmx-cups-src-ThermalReceipt-3.0.0.0.tar.gz`, en ftp.epson.com). No nombra la TM-T20IV-L, pero funciona. Al PPD de 203 dpi se le cambió la hoja a 80 × 300 mm con 72 imprimibles de ancho, el corte por página y el recorte del blanco arriba y abajo (`TmxPaperReduction Both`).
- **Medidas:** el recibo se mide en partes del ancho de la hoja, no en milímetros. En el equipo de la contadora (Windows) salía diminuto: Chrome tenía elegida otra hoja, armaba el recibo en carta y al pasarlo al rollo quedaba a un tercio (reproducido el 29-dic con la hoja en carta). Ahora llena el ancho con cualquier hoja y, en rollo, mide lo mismo que antes. Con carta elegida entran unos 103 mm de recibo por hoja: uno largo (la devolución de ahorro con sus firmas, un cobro de muchas líneas) sale en dos papeles, por eso igual hay que elegir el papel de rollo (pasos de abajo). Un recibo en rollo mandado por error a la impresora de hojas sale grande.
- **Windows:** controlador «Advanced Printer Driver» de Epson para la TM-T20IV-L. Configuración, una sola vez por equipo:
  1. Configuración, Bluetooth y dispositivos, Impresoras y escáneres, la Epson TM-T20IV, «Preferencias de impresión»: papel de rollo de 80 mm (`Roll Paper 80 x 297 mm`), corte al final de cada página y ahorro de papel arriba y abajo. Aceptar.
  2. En Chrome, al imprimir un recibo: destino la Epson TM-T20IV; en «Más opciones», tamaño del papel de rollo de 80 mm, márgenes «Ninguno», escala «Predeterminada» (100) y sin encabezados ni pies de página. Chrome lo recuerda.
  3. Para egresos y reportes se cambia el destino a la impresora de hojas, con papel carta; para la hoja de ruta, la misma impresora con papel oficio.
- En el diálogo de Chrome: escala 100 % y márgenes ninguno.
- **Papel de referencia:** el recibo de cobro impreso el 28-dic desde Firefox en Linux, aprobado por el CTO. En los navegadores de Windows tiene que salir igual.
- **Firefox en Windows (foto del 29-dic; la contadora usa Chrome y probó también con este):** con el papel de rollo bien elegido y márgenes «Predeterminado», el recibo salía al 68 % del ancho, porque Firefox descuenta esos márgenes de las medidas `vw`. Desde el 29-dic las medidas salen del ancho del propio recibo y llena el rollo con cualquier margen (comprobado con Firefox 162 y Chrome generando el papel). Ajustes: destino la Epson TM-T20IV-L, papel `Roll Paper 80 x 297 mm`, márgenes «Ninguno» y sin «Imprimir encabezados y pies de página».

## Reglas comunes

- Monto en letras (NUM-02): mayúsculas, «… 00/100 Bs»; correcto de 0,10 a 999.999,99 con prueba unitaria.
- Reimpresión (AUX-06): los recibos salen marcados **COPIA**; la hoja de ruta no (27-dic, pedido de la analista). No crea cobro ni asiento.
- Recibo anulado: se puede reimprimir marcado **ANULADO**.
- Hora y fecha: las de la operación, en `America/La_Paz`.
- Impresión desde el navegador con CSS `@page { size: letter; margin: 0 }` y posiciones absolutas en `pt`; una hoja por recibo HR.
- Pendiente: calibrar contra el formulario de hoja de ruta en blanco y la impresora real de ventanilla. La app ya no tiene ajuste de desplazamiento (27-dic): si no calza, se corrige en las posiciones del código.
