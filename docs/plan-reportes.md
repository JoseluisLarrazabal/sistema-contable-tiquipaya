# Plan: los cuatro reportes diarios (REP-01 a REP-04)

| | |
|---|---|
| Fecha | 20-dic-2026 |
| Historias | REP-01 (3), REP-02 (2), REP-03 (2), REP-04 (3) |
| Rama | `feat/rep-reportes-diarios` |
| Referencia | Los cuatro reportes que la contadora imprime hoy. Están en la carpeta de fuentes, que no se versiona |
| Decisión | Dirección técnica, con potestad delegada por el CTO (18-dic) |

## Objetivo

La contadora elige un periodo, ve el reporte, lo imprime (o lo guarda como PDF) y lo baja a Excel. Los totales coinciden siempre con `/caja`.

## Los reportes

| Reporte | Contenido | Totales |
|---|---|---|
| Ingresos por documento (REP-01) | Fecha, número, cliente, código, cantidad, Bs y $us. Agrupado por grupo (servicios, materiales, otros) y por concepto | Por concepto, por grupo y general, con cantidad |
| Resumen de ingresos (REP-02) | Código, concepto, cantidad, Bs y $us, por grupo | Por grupo y general |
| Caja de ahorro (REP-03) | Fecha y hora, operación, cliente, detalle, número, ingreso y egreso | Saldo inicial, ingresos, egresos y saldo final |
| Ingresos y egresos (REP-04) | Lo mismo para las cajas de ingresos, con ingreso en Bs y en $us y egreso | Saldo inicial, totales, saldo en efectivo en Bs y en dólares |

## Decisiones

1. **Los totales salen de una sola definición.** Todo se apoya en `app.caja_movimiento`, la misma vista que usa `/caja`. REP-03 y REP-04 son el mismo reporte para cajas distintas. REP-02 es la suma de REP-01.
2. **Ingresos y ahorro nunca se suman, ni Bs con dólares** (CTO, 14-dic). El reporte actual mezcló un recibo de ahorro en la caja diaria: no se copia ese defecto.
3. **REP-01 y REP-02 cubren todo lo que entra en las cajas de ingresos por un concepto.** Los traspasos entre cajas no son ingresos y quedan fuera. Garantías, aportes y saldo inicial van en el grupo «Otras entradas», con subtotal propio, para no llamar ingreso a lo que no lo es.
4. **Anulaciones.** Una operación cuenta en su fecha y su anulación en la suya, con signo contrario. Si las dos caen en el periodo, sale una sola fila marcada «Anulado» que suma cero. Si solo cae la anulación, sale en negativo y dice qué recibo anula.
5. **Una respuesta, no una tabla.** Las funciones devuelven un `jsonb`: PostgREST corta en 1000 filas sin avisar y un mes tiene unas 3000.
6. **Periodo.** Un día por defecto. Hasta 31 días en los reportes con detalle y hasta 366 en el resumen. Nunca fechas futuras.
7. **Impresión del navegador, carta.** Vertical en REP-01 y REP-02, horizontal en REP-03 y REP-04. El encabezado de la tabla se repite en cada hoja. Lleva sindicato, título, periodo, fecha y hora de impresión, y usuario.
8. **Excel de verdad (.xlsx)**, con importes como números y fechas como fechas. Los nombres van como texto: una celda que empieza con `=` no se ejecuta.
9. **Egresos por banco.** El reporte actual separa efectivo y banco. Hoy solo hay efectivo: la línea aparece cuando exista BAN-01.
10. **Roles:** CON y ADM.

## Pasos

1. Migración `20261229100000_reportes.sql`: `reporte_ingresos(p_desde, p_hasta)`, `resumen_ingresos(p_desde, p_hasta)` y `reporte_caja(p_tipo, p_desde, p_hasta)`.
2. pgTAP `109_reportes.test.sql`.
3. Pantalla `/reportes`, entrada «Reportes» del menú, hoja de impresión y descarga de Excel.
4. Datos de demostración, solo si los actuales no alcanzan para ver los cuatro.

## Verificación

- Para un mismo día, REP-03 y REP-04 dan lo mismo que `caja_diaria`, caja por caja. Para un mes, la suma de los días.
- REP-02 es igual a la suma de REP-01 y a las entradas de las cajas de ingresos menos los traspasos.
- Anulación del mismo día, de otro día dentro del periodo y fuera del periodo.
- Un mes con 3000 operaciones: no se pierde ninguna fila y tarda menos de un segundo en local.
- Otra organización y rol AUX: sin acceso.
- Navegador a 1366 y 760, PDF de un reporte de varias hojas y Excel abierto con LibreOffice.

## Decisiones tomadas al implementar (20-dic)

- **Grupos.** Servicios = `ingreso_libre`, `ingreso_restringido` y `cobro_cxc`; Materiales = `material`; Otras entradas = el resto (garantía, aporte patrimonial, pasivo de terceros). Una sola fuente: `app.filas_ingresos`; REP-02 es REP-01 sin documentos (`app.ingresos_json`).
- **Bs y $us.** Las columnas siguen la moneda de la caja de la operación; nunca se convierte ni se suma entre ellas.
- **Anulación dentro del periodo.** Cuenta cuando la anulación cae en el periodo (sale la fila del original marcada y no suma); la anulación de un original anterior sale en negativo con el recibo que anula.
- **Anulaciones de días anteriores (REP-03/04).** Línea aparte, igual que en /caja (`anulaciones_previas`): no resta de ingresos ni de egresos. saldo_final = inicial + ingresos − egresos + anulaciones_previas.
- **Caja.** Ingreso = lo que suma a la caja y egreso lo que resta (traspasos incluidos). `saldo_final = saldo_inicial + ingresos − egresos`; coincide con `caja_diaria` del último día. Dólares: REP-04 siempre; REP-03 solo si la caja en dólares tiene saldo o movimientos.
- **Retenciones.** REP-01/02 suman el importe de las líneas (bruto); `/caja` suma el neto de retenciones. Hoy ninguna pantalla registra retenciones; cuando exista, hay que mostrarlas en el reporte para que cuadre.
- **Excel.** `write-excel-file` (4.1.21, MIT, sin vulnerabilidades en `pnpm audit`); `exceljs` quedó descartada en `docs/arquitectura.md`. Ruta `/reportes/excel` (CON y ADM, 401/403/400 con texto).
- **Ruta.** Una sola página `/reportes?r=<reporte>&desde=&hasta=`; impresión del navegador con `@page` con nombre (carta vertical u horizontal).

## Filtro y arqueo (30-dic)

### Filtro de los movimientos de caja

En «Control de ingresos y egresos de caja» y en el de la caja de ahorro (mismo componente). Además de fechas y cajas: **Mostrar** (todo, solo ingresos, solo egresos), **Operación** (los conceptos de los recibos del periodo) y **Buscar** (persona, detalle o número de recibo, sin distinguir tildes ni mayúsculas).

- Van en la URL (`mostrar`, `operacion`, `q`) y se aplican igual en pantalla, papel y Excel con `filtrarCaja` (`src/lib/reportes.ts`). `leerFiltro` valida y recorta lo que llega.
- Con un filtro puesto, la cabecera lo dice, hay un **total de lo filtrado** (sin anulados, por moneda; las anulaciones de días anteriores, aparte) y los saldos quedan rotulados como **de toda la caja**.
- «Operación» mira todos los conceptos del recibo (`conceptos`, que `reporte_caja` devuelve desde `20270303000000`), no el texto «Hoja de ruta (+2)». Un recibo de varios conceptos entra entero y el total lo dice («Recibos con: …» y una nota).
- Con varias cajas, un traspaso filtrado cuenta en la que entrega y en la que recibe: el total lo avisa.
- Los atajos de fecha conservan el filtro. Las pestañas no lo arrastran, igual que las cajas marcadas.

### Pestaña «Arqueo»

Pedido de Anett: imprimir el arqueo de lo que salió y entró, en Reportes. Una caja de efectivo (un banco no se arquea; se abre en la caja propia de quien entra, si tiene) y un periodo de hasta 31 días, hoy por omisión; carta vertical y Excel.

- Un conteo es del día que se contó: el de su precierre si lo tiene, aunque se haya hecho al día siguiente. La hoja muestra la fecha y hora reales del conteo.
- Saldo inicial, lo que entró y lo que salió con sus totales, saldo final según el sistema, los conteos del periodo (o «No se contó…») y las dos firmas del arqueo (`FirmasArqueo`, la misma que la impresión de cada conteo).
- El dinero sale de `reporte_caja` (mismas cifras que «Ingresos y egresos»). Los conteos y los nombres de las firmas, de `arqueos_periodo` (migración `20270303000000`, solo lectura, prueba 247): `arqueos_anteriores` trae los últimos 100 sin mirar fechas y de un periodo viejo diría que no se contó.
- **Roles:** los de Reportes (CON, ADM, VEN y FIS). No ven nada que no vieran ya con `arqueo_detalle` y `reporte_caja`.
- Las firmas toman los nombres del último conteo del periodo; sin conteo, quedan para escribir (en la caja del delegado, con su nombre).
