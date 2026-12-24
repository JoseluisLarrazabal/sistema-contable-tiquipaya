# Formatos de impresión (COM-01, AUX-06, NUM-02)

Fuente: PDF de ejemplo que entregó la contadora (carpeta de fuentes ignorada, `Tipos de reportes…/`). Las posiciones salen de `pdftotext -bbox` sobre esos PDF. Unidades: puntos (1/72 in), origen arriba a la izquierda, hoja **carta 612 × 792 pt**. `x`/`y` = esquina superior izquierda del texto; tamaño = alto aproximado de la caja de texto. Los datos de ejemplo de este documento son **ficticios**.

Decisión del CTO (10-dic): estos tres formatos (hoja de ruta, recibo de ahorro, venta de materiales) se mantienen con sus mismos campos, orden y textos.

## 1. Hoja de ruta (serie HR): impresión sobre formulario preimpreso

Solo se imprimen los **datos**; el formulario (logo, rótulos, casillas) ya viene impreso. Por eso las posiciones importan y se calibran contra el formulario en blanco (pedido a la contadora el 14-dic, **sin respuesta aún**). Una hoja = un recibo HR = una semana.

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

Un solo RECIBO-COBRO por cobro de ventanilla (hojas, semanas atrasadas, nivelación y frecuencias), con la cabecera del recibo de ahorro y una tabla que crece con las líneas. Detalle en [`plan-recibo-unico.md`](plan-recibo-unico.md).

## 2. Recibo de ahorro (serie AH): ticket térmico de 80 mm × 80 mm

Se imprime en ticket térmico de **80 mm × 80 mm** (confirmado el 22-dic-2026). El diseño usa un formato vertical compacto con los mismos datos del recibo: título, número, fecha y hora, titular, placa, línea, semana y gestión, concepto, cantidad, precio unitario, importe, monto en letras y total. El recibo lleva sello COPIA o ANULADO cuando corresponde.

La tabla siguiente corresponde al formato de hoja carta de referencia de la contadora; el ticket térmico resume esos mismos campos en 80 mm de ancho.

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

## Reglas comunes

- Monto en letras (NUM-02): mayúsculas, «… 00/100 Bs»; correcto de 0,10 a 999.999,99 con prueba unitaria.
- Reimpresión (AUX-06): marcada como **COPIA**; no crea cobro ni asiento.
- Recibo anulado: se puede reimprimir marcado **ANULADO**.
- Hora y fecha: las de la operación, en `America/La_Paz`.
- Impresión desde el navegador con CSS `@page { size: letter; margin: 0 }` y posiciones absolutas en `pt`; una hoja por recibo HR.
- Pendiente: calibrar contra el formulario de hoja de ruta en blanco y la impresora real de ventanilla (desplazamiento x/y configurable).
