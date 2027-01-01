# Formatos de impresión (COM-01, AUX-06, NUM-02)

Fuente: PDF de ejemplo que entregó la contadora (carpeta de fuentes ignorada, `Tipos de reportes…/`). Las posiciones salen de `pdftotext -bbox` sobre esos PDF. Unidades: puntos (1/72 in), origen arriba a la izquierda, hoja **carta 612 × 792 pt**. `x`/`y` = esquina superior izquierda del texto; tamaño = alto aproximado de la caja de texto. Los datos de ejemplo de este documento son **ficticios**.

Decisión del CTO (10-dic): estos tres formatos (hoja de ruta, recibo de ahorro, venta de materiales) se mantienen con sus mismos campos, orden y textos. **Desde el 29-dic solo vale para la hoja de ruta;** el papel de cada documento está en la sección 0.

## 0. Papel de cada documento (CTO, 29-dic)

Lo fija el documento, no el puesto: ya no existe la lista «Papel de los recibos».

| Papel | Documentos |
|---|---|
| Rollo de 80 mm | Recibo de cobro (semanas atrasadas, nivelación con su ahorro nivelado, frecuencias y derecho al trabajo), ahorro, otros ingresos, venta de materiales. **Cuentas por cobrar** (cobro y préstamo entregado) y devolución de ahorro, con las tres firmas |
| 1/3 de carta (21,6 × 9,3 cm) | Egresos y **cuentas por pagar** (pago y préstamo recibido), con el formato del RECIBO-COBRO del sindicato y las tres firmas |
| Carta | Kardex, reportes, stock, estados financieros y Contabilidad. Mayor y Sumas y Saldos, en carta horizontal (antes A4) |
| Oficio | Hoja de ruta, sobre su formulario |
| Sin cambios, no están en la tabla del CTO | Arqueos, constancias de traspaso y boletas de pago: media carta. La boleta de pago tiene el formato de la hoja del sindicato (30-dic, [`plan-planillas.md`](plan-planillas.md)) |

La función es `papelDe` (`src/lib/impresion.ts`). `imprimir_recibos` dice si el recibo mueve una deuda y cuál (`deuda`, `deuda_codigo`; migración `20270301000000`).

## 1. Hoja de ruta (serie HR): impresión sobre formulario preimpreso

Solo se imprimen los **datos**; el formulario (logo, rótulos, casillas) ya viene impreso. Por eso las posiciones importan y se calibran contra el formulario en blanco (pedido a la contadora el 14-dic, **sin respuesta aún**). Una hoja = un recibo HR = una semana. **Papel (CTO, 29-dic): oficio.** El sistema no declara el tamaño: usa el elegido en la impresora de hojas, y las posiciones se miden desde el borde superior izquierdo, así que no cambian.

**Letra (CTO, 29-dic): 2 pt más en cada dato** que las medidas de estas tablas (de 9 a 13 pt). Cada dato queda sobre su mismo renglón y crece hacia arriba. Un nombre de más de 25 letras (35 en la franja de arriba) crece menos, para no pisar la hora ni salir de la hoja.

**Posiciones corregidas el 31-dic** con la foto de una hoja real impresa en la Epson del sindicato («está imprimiendo muy arriba»): los datos bajan unos 3,5 mm, los números entran en sus casillas, el importe va en su renglón y nada pisa la línea de corte. Medido sobre la foto, no con regla: falta confirmarlo con otra hoja impresa.

Cuerpo (texto horizontal):

| Campo | Ejemplo | x | y | Tamaño | Peso |
|---|---|---|---|---|---|
| Línea del vehículo | 120 | 62 | 51 | 11 | negrita |
| Nombre del titular | PEREZ QUISPE JUAN | 200 | 30 | 7 | negrita |
| Placa | 1234 ABC | 212 | 48 | 8 | negrita (serif) |
| Día | 03 | 213 | 63 | 8 | negrita |
| Mes | 11 | 254 | 63 | 8 | negrita |
| Año | 2026 | 304 | 63 | 8 | negrita |
| Importe | 90 Bs. | 327 | 47 | 9 | negrita |
| Hora | 14:14 | 428 | 30 | 7 | normal |
| Número HR | 18705 | 434 | 53 | 11 | negrita |
| Semana | 45 | 535 | 55 | 11 | negrita |

Talón (texto girado 90° en sentido antihorario; se lee de abajo hacia arriba; `x`,`y` = caja ya girada):

| Campo | Ejemplo | x | y (de–a) | Tamaño |
|---|---|---|---|---|
| Línea | 120 | 121 | 249–268 | 11 |
| Importe con decimales (sin girar) | 90.00 | 193 | 111 | 8 (serif) |
| Número HR | 18705 | 238 | 193–227 | 11 |
| Semana | 45 | 238 | 138–151 | 11 |
| Nombre del titular | PEREZ QUISPE JUAN | 268 | 134–240 | 7 |
| Importe | 90 Bs | 317 | 125–151 | 9 |
| Placa | 1234 ABC | 316 | 206–243 | 8 |
| Año | 2026 | 337 | 127–146 | 8 |
| Mes | 11 | 337 | 190–199 | 8 |
| Día | 03 | 337 | 238–248 | 8 |
| Hora | 14:14 | 350 | 100–121 | 7 |

Desde AUX-08 la hoja se imprime aparte del recibo, con su propio botón, y se puede apagar en Configuración.

## 1.b Recibo del cobro (CTO, 30-dic)

Reemplaza la regla del 29-dic («el ahorro va en el mismo recibo»). La hoja de ruta ya lleva su precio en el formulario, así que **no se repite en el rollo**.

| Cobro | Sale |
|---|---|
| Semana actual, al día, con ahorro | La hoja de ruta y, en rollo, solo el recibo del ahorro |
| Semana actual, al día, sin ahorro | La hoja de ruta; nada en rollo |
| Con semanas atrasadas | En rollo, el RECIBO-COBRO de las atrasadas (importe y qué semanas; si se niveló su ahorro, también esa línea) y, aparte, el recibo del ahorro de la semana actual; y la hoja de ruta de la actual |
| Frecuencias, nivelación y derecho al trabajo | RECIBO-COBRO en rollo (no tienen formulario) |

Las semanas adelantadas que se pagan con la actual llevan su hoja cada una y su ahorro va con el de la actual. Con «Imprimir la hoja de ruta» apagado en Configuración, las hojas vuelven al RECIBO-COBRO (no habría otro papel). Donde solo hay hoja de ruta no se ofrece «Recibo». La regla vive en `armarImpresion` (`src/lib/impresion.ts`); `recibos_de_grupo` y `ultimos_cobros` la respetan en la base. Desde Cobrar el rollo sale siempre en 80 mm.

## 2. 1/3 de carta: egresos y cuentas por pagar

- **De dónde sale:** de la foto de un RECIBO-COBRO del sindicato (21-dic), impreso en una tira de 1/3 de carta: emblema a la izquierda, título al centro, número en recuadro a la derecha, recuadro de lugar, fecha y señor, tabla de código, descripción, cantidad, precio e importe, «Son» y total. **No hay un egreso del sindicato como modelo:** si el suyo es distinto, se ajusta.
- **Papel:** no declara tamaño. Con la tira cortada, elegir en la impresora un papel personalizado de 216 × 93 mm: sale un comprobante por tira. Con carta entera salen hasta tres por hoja, para cortar. Firefox lo encogía al 43 % en la tira (visto generando el PDF en Linux), porque el `@page` general declaraba carta (vertical); desde el 31-dic no declara tamaño y los documentos de media carta lo piden por su nombre (`media-carta`).
- **Textos largos:** la letra baja de 8 a 7 pt cuando los renglones no entran. Medido con 14 casos (glosa de varias líneas, placa, retención y todo al máximo): siempre una tira. La glosa se imprime seguida, sin sus saltos de línea.

El recibo de ahorro, el de cobro y la venta de materiales en carta se quitaron el 29-dic: esos documentos salen solo en rollo.

## 4. Rollo de 80 mm (Epson TM-T20IV-L)

- Cabezal de 72 mm a 203 dpi (576 puntos), solo negro. El recibo usa 70 mm: 1 mm libre a cada lado para que un desvío del rollo no corte letras. Letra de 10 pt con trazo de 0,2 pt, porque la normal sale tenue; emblema de 20 mm sin grises.
- El recibo no declara alto: va arriba en la hoja de la impresora, sin márgenes, y el controlador recorta el blanco y corta. Si se le declara un alto, Chrome lo centra en la hoja y llena el hueco con la fecha, la dirección y «1/1». Un cobro mide unos 92 mm.
- **Linux:** controlador oficial de Epson, «TM Series Printer Driver for Linux» 3.0.0 (`tmx-cups-src-ThermalReceipt-3.0.0.0.tar.gz`, en ftp.epson.com). No nombra la TM-T20IV-L, pero funciona. Al PPD de 203 dpi se le cambió la hoja a 80 × 300 mm con 72 imprimibles de ancho, el corte por página y el recorte del blanco arriba y abajo (`TmxPaperReduction Both`).
- **Medidas:** el recibo se mide en partes del ancho de la hoja, no en milímetros. En el equipo de la contadora (Windows) salía diminuto: Chrome tenía elegida otra hoja, armaba el recibo en carta y al pasarlo al rollo quedaba a un tercio (reproducido el 29-dic con la hoja en carta). Ahora llena el ancho con cualquier hoja y, en rollo, mide lo mismo que antes. Desde el 31-dic (foto de una cuenta por cobrar que salía en dos papeles) el recibo que no entra en la hoja elegida **se reduce lo justo y sale en uno solo** (ver «Un solo papel»). Igual hay que elegir el papel de rollo (pasos de abajo): con carta en la Epson, el controlador vuelve a encoger la hoja y la letra queda chica. Un recibo en rollo mandado por error a la impresora de hojas sale grande.
- **Un solo papel:** antes de abrir el diálogo, `imprimirComo` mide cada recibo (alto por ancho) y el CSS le limita el ancho a lo que la hoja deja de alto, sea cual sea (rollo de 80 × 297 u 80 × 200, carta, A4 u oficio). Si ya cabe, mide exactamente lo mismo que antes. **No baja del 50 %:** en una hoja carta todavía mide 108 mm, más que en el rollo; si el controlador pasa esa carta al rollo, la letra queda en unos 5 pt, lo mínimo que se tomó como legible. Con ese límite entran en carta la devolución de ahorro y las cuentas por cobrar con sus firmas (salen con letra de unos 6 pt) y un recibo de unas 10 líneas de material o 6 de cobro. Lo que no entra ni así sigue en otro papel, sin partir una línea, el total con su «Son» ni el bloque de firmas, que va entero.
- **Firefox con márgenes «Predeterminado»:** para reducir, cuenta la hoja unos 25 mm más corta de lo que es. Solo afecta a un recibo que pase de 27 cm en 80 × 297 (o de 17 cm en 80 × 200): sale algo más chico. Con «Ninguno» no pasa.
- **Windows:** controlador «Advanced Printer Driver» de Epson para la TM-T20IV-L. Configuración, una sola vez por equipo:
  1. Configuración, Bluetooth y dispositivos, Impresoras y escáneres, la Epson TM-T20IV, «Preferencias de impresión»: papel de rollo de 80 mm (`Roll Paper 80 x 297 mm`), corte al final de cada página y ahorro de papel arriba y abajo. Aceptar.
  2. En Chrome, al imprimir un recibo: destino la Epson TM-T20IV; en «Más opciones», tamaño del papel de rollo de 80 mm, márgenes «Ninguno», escala «Predeterminada» (100) y sin encabezados ni pies de página. Chrome lo recuerda.
  3. Para lo demás se cambia el destino a la impresora de hojas: egresos y cuentas por pagar, en la tira de 216 × 93 mm o en carta; reportes, en carta; hoja de ruta, en oficio.
- En el diálogo de Chrome: escala 100 % y márgenes ninguno.
- **Papel de referencia:** el recibo de cobro impreso el 28-dic desde Firefox en Linux, aprobado por el CTO. En los navegadores de Windows tiene que salir igual.
- **Firefox en Windows (foto del 29-dic; la contadora usa Chrome y probó también con este):** con el papel de rollo bien elegido y márgenes «Predeterminado», el recibo salía al 68 % del ancho, porque Firefox descuenta esos márgenes de las medidas `vw`. Desde el 29-dic las medidas salen del ancho del propio recibo y llena el rollo con cualquier margen (comprobado con Firefox 162 y Chrome generando el papel). Ajustes: destino la Epson TM-T20IV-L, papel `Roll Paper 80 x 297 mm`, márgenes «Ninguno» y sin «Imprimir encabezados y pies de página». Para un reporte apaisado (Mayor, Sumas y Saldos, planilla), si la vista previa sale vertical y chica, elegir Orientación «Horizontal».

## Reglas comunes

- Monto en letras (NUM-02): mayúsculas, «… 00/100 Bs»; correcto de 0,10 a 999.999,99 con prueba unitaria.
- Reimpresión (AUX-06): los recibos salen marcados **COPIA**; la hoja de ruta no (27-dic, pedido de la analista). No crea cobro ni asiento.
- Recibo anulado: se puede reimprimir marcado **ANULADO**.
- Hora y fecha: las de la operación, en `America/La_Paz`.
- Impresión desde el navegador con posiciones absolutas en `pt` y `@page` sin tamaño ni márgenes; una hoja por recibo HR.
- Pendiente: calibrar contra el formulario de hoja de ruta en blanco y la impresora real de ventanilla. La app ya no tiene ajuste de desplazamiento (27-dic): si no calza, se corrige en las posiciones del código.
