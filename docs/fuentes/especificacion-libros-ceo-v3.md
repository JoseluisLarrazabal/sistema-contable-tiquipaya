> Documento del CEO, enviado al grupo con Anett el 23-dic-2026 y recibido en el repositorio el 25-dic. Se conserva como llegó. Reemplaza a la [V2](especificacion-libro-diario-ceo-v2.md), que solo cubría el Diario. Qué se adoptó y qué se resolvió de otra forma: [`respuestas-ceo-2026-12-23-grupo.md`](respuestas-ceo-2026-12-23-grupo.md).

# QUIVO — Libro Diario, Libro Mayor y Sumas y Saldos
## Especificación consolidada V3.0 | Lógica contable, UI y exportables
**Proyecto:** Sistema Contable Integral — Sindicato Mixto de Transportistas Tiquipaya.

## 1. Instrucción prioritaria para el desarrollador y su IA
**Mejorar, no reconstruir.** Inspeccionar primero los reportes, consultas, componentes, tokens, exportadores y pruebas existentes. Comparar cada criterio con el código real; conservar lo correcto. Limitar los cambios a lógica de consulta, cálculo y presentación de estos tres reportes. Las reglas de integridad descritas son criterios de verificación; no autorizan modificar procesos de registro. No modificar asientos de origen, cobros, permisos, arquitectura, contratos API, esquema de datos ni módulos operativos. Si falta información o se requiere un cambio estructural, documentarlo y solicitar aprobación. No crear datos ficticios en producción ni sustituir códigos existentes.

Las NIIF no prescriben un formato único para estos libros o reportes internos. Se propone técnica contable por partida doble, trazabilidad e integridad; validar requisitos bolivianos aplicables y firmas con la contadora. No afirmar certificación NIIF.

## 2. Reglas comunes
- Entidad, gestión, periodo explícito desde/hasta inclusive, moneda BOB, alcance de cuentas y fondos. Consultar hasta la gestión completa, sin límite arbitrario mensual. Respetar fecha contable y gestión asignada existentes: hojas de la semana 1 de 2027 cobradas desde 28/12/2026 pertenecen a gestión 2027 según regla confirmada; no inferir una nueva fecha contable ni excluirlas por año calendario.
- Saldo anterior: movimientos contabilizados anteriores al rango, incluida apertura si precede al rango. Si apertura está dentro del rango, incluirla una sola vez como movimiento. Saldo firmado = anterior + Debe − Haber; positivo D, negativo A, cero neutral. Precisión decimal; orden estable por fecha, asiento y partida. Calcular antes de paginar.
- Una fuente de cálculo para web, PDF y Excel. Exportar toda la consulta, no solo página visible. Identificar filtros parciales, fecha/hora de emisión y operaciones pendientes de contabilización cuando el control existente lo permita. Una búsqueda textual no debe alterar silenciosamente el saldo cronológico.
- Fondo es dimensión analítica, no cuenta ni asiento adicional. NULL no equivale a Bolsa Común. No crear fondos nuevos. Distinguir saldo contable por partidas etiquetadas de distribución operativa del efectivo; no atribuir automáticamente a Caja los fondos de la contrapartida.

## 3. Identidad visual QUIVO (corregida: azul)
Usar los tokens oficiales del repositorio, no la paleta amarilla de los prototipos anteriores. No se ha verificado el manual de marca. Ejemplo orientativo, solo si se necesita una referencia: azul profundo #16345B, azul primario #2563EB, azul tenue #EFF6FF, gris #F3F5F8, blanco #FFFFFF. No introducir una identidad paralela ni cambiar el tema global.

| Elemento | Diario | Mayor | Sumas y Saldos |
|---|---|---|---|
| Encabezado | Azul profundo | Azul profundo | Azul profundo |
| Filas | Blanco/azul tenue por asiento completo | Blanco/azul tenue por asiento relacionado | Tonos azules y grises por jerarquía |
| Saldo anterior | No aplica | Gris suave | Columnas agrupadas |
| Saldo final | No aplica | Azul tenue, negrita | Columnas agrupadas |
| Totales | Azul profundo, texto claro | Igual | Igual |

Importes alineados a derecha, dos decimales, cifras tabulares; glosas con ajuste de línea; encabezados fijos, desplazamiento horizontal y contraste accesible. No depender solo del color para advertencias o jerarquías. Respetar modo oscuro existente. En PDF moderar tintas y garantizar legibilidad monocroma.

## 4. Exportables: estándar compartido
PDF preferentemente A4 horizontal, encabezado institucional con nombre del sindicato, NIT si corresponde y está disponible, título, gestión, «Del DD/MM/AAAA al DD/MM/AAAA», moneda, filtros y alcance. Repetir encabezados en páginas sucesivas; evitar cortes de filas y grupos cuando sea viable; numerar páginas, fecha/hora de emisión, totales al cierre y leyendas de símbolos. Firmas solo según control interno, no inventar responsables. No imprimir controles web ni botones. Excel: encabezado institucional y metadatos, códigos como texto, fechas reales, importes numéricos, filtros y formatos de dos decimales. Hojas analíticas adicionales propuestas solo si compatibles con exportador actual; no ampliar arquitectura sin aprobación.

## 5. Libro Diario — sistema y exportables

### Diario — 1. Objetivo

Perfeccionar el Libro Diario existente cronológico, continuo, tabular y auditable. No presentar cada asiento como una tarjeta o comprobante independiente. Mantener la partida doble y añadir Fondo como dimensión analítica complementaria, en la última columna. Las NIIF no prescriben un formato único de Libro Diario.

### Diario — 2. Encabezado del reporte

- Sindicato Mixto de Transportistas Tiquipaya.
- LIBRO DIARIO.
- Gestión contable, periodo consultado y moneda (bolivianos).
- Numeración de páginas en impresión.

### Diario — 3. Ejemplo completo

**Gestión:** 2027 · **Periodo:** 04/01/2027 al 04/01/2027 · **Moneda:** BOB.

| Fecha contable | N.º asiento | Tipo | N.º comprobante | Código | Cuenta contable | Glosa | Debe (Bs) | Haber (Bs) | Fondo |
|---|---|---|---|---|---|---|---:|---:|---|
| 04/01/2027 | 000001 | Ingreso | ING-2027-000001 | 1110109 | Caja de la auxiliar | Por concepto de venta de hoja de ruta, semana 2, gestión 2027, placa 1234-ABC, según recibo 000001. | 90,00 | — | — |
| | | | | 4110101 | Venta de hojas | | — | 57,00 | Administración |
| | | | | 4110101 | Venta de hojas | | — | 18,00 | Pro-Canastón |
| | | | | 4110101 | Venta de hojas | | — | 3,00 | Pro-Deporte |
| | | | | 4110101 | Venta de hojas | | — | 6,00 | Pro-Festividad |
| | | | | 4110101 | Venta de hojas | | — | 6,00 | FAS |
| | | | | | **Subtotal asiento 000001** | | **90,00** | **90,00** | |
| 04/01/2027 | 000002 | Ingreso | ING-2027-000002 | 1110109 | Caja de la auxiliar | Por concepto de cobro de cuota sindical, gestión 2027, placa 5678-DEF, según recibo 000002. | 60,00 | — | — |
| | | | | 4120101 | Cuota sindical | | — | 60,00 | Administración |
| | | | | | **Subtotal asiento 000002** | | **60,00** | **60,00** | |
| 04/01/2027 | 000003 | Ingreso | ING-2027-000003 | 1110109 | Caja de la auxiliar | Por concepto de recepción de garantía de alquiler, según contrato y recibo 000003. | 1.000,00 | — | — |
| | | | | 2140103 | Garantías recibidas (pasivo) | | — | 1.000,00 | — |
| | | | | | **Subtotal asiento 000003** | | **1.000,00** | **1.000,00** | |
| | | | | | **TOTAL GENERAL** | | **1.150,00** | **1.150,00** | |

**Total de asientos:** 3. **Diferencia:** Bs 0,00. Los códigos, nombres, fechas, placas y correlativos son ilustrativos; contrastar con el catálogo definitivo.

### Diario — 4. Datos y trazabilidad (verificar campos existentes; no cambiar esquema)

###### Encabezado del asiento

- Identificador interno, número correlativo, gestión, fecha contable, fecha y hora real de registro.
- Tipo (ingreso, egreso, traspaso, ajuste, apertura, cierre, traspaso de plan de cuentas/reclasificación), número de comprobante, glosa general.
- Módulo y operación de origen, documento de respaldo, usuario responsable, autorización cuando corresponda, estado y referencia al asiento original en correcciones.

###### Partidas

- Identificador de cuenta o subcuenta de movimiento, código y denominación.
- Debe, Haber, glosa particular opcional, `fondo_id` nullable y referencia a socio, vehículo o tercero cuando corresponda.
- Usar importes decimales exactos, no flotantes binarios.

Fondo no es una cuenta adicional ni un movimiento de dinero independiente. Debe leerse de las partidas correspondientes, conservar su historial y permitir informes analíticos. Una garantía recibida aumenta Caja y Pasivo, no ingresos ni fondos. No asignar automáticamente Bolsa Común a partidas sin fondo. El tipo Ingreso del comprobante identifica una entrada de efectivo, no necesariamente un ingreso contable.

### Diario — 5. Interfaz y filtros

- Tabla continua con las diez columnas del ejemplo, encabezados fijos, agrupación visual por asiento y acceso al comprobante original.
- Filtros: gestión, fecha inicial/final, tipo, cuenta/subcuenta, fondo (incluido sin fondo), comprobante y búsqueda por glosa, placa o socio.
- Consultar desde un día hasta la gestión completa, sin límite artificial de 31 días. Considerar la regla de gestión 2027 para hojas cobradas del 28 al 31 de diciembre de 2026; distinguir fecha real, fecha contable, gestión y semana operativa.
- Si una partida coincide con un filtro, mostrar el asiento completo. Los totales del Diario filtrado deben sumar los asientos completos incluidos; un informe por fondo puede mostrar importes analíticos por separado, claramente identificados.
- Vista resumida opcional para partidas de la misma cuenta distribuidas entre fondos; vista detallada disponible siempre. Ocultar la columna Fondo no modifica los datos.
- Paginación sin dividir asientos en la interfaz; en impresión, repetir encabezados y señalar continuaciones si un asiento excede una página.
- PDF horizontal y Excel. En Excel repetir fecha, asiento, tipo, comprobante y glosa general en cada partida para permitir filtros; evitar que subtotales se confundan con partidas al procesar datos (hoja de datos plana y hoja de presentación, si corresponde).

### Diario — 6. Integridad y auditoría

- Debe = Haber por asiento; cada partida tiene un importe positivo en un solo lado.
- Solo contabilizar en cuentas habilitadas para movimiento.
- Asientos contabilizados inmutables; corregir mediante reversión o ajuste trazable.
- Bloquear periodos cerrados salvo reapertura autorizada.
- Evitar duplicidad de contabilización de operaciones de origen; registrar de forma atómica.
- Actualizar Diario, Mayor y Sumas y Saldos a partir de las mismas partidas contabilizadas, sin proceso separado de mayorización.
- Cuentas vinculadas a módulos operativos: impedir asientos manuales libres, pero permitir ajustes controlados que mantengan consistencia entre módulo y Mayor.

### Diario — 7. Criterios de aceptación para el desarrollador y su IA

- [ ] El ejemplo genera tres asientos y totales Debe/Haber de Bs 1.150,00.
- [ ] La hoja de Bs 90 distribuye 57/18/3/6/6 sin duplicar el ingreso.
- [ ] La garantía de Bs 1.000 se registra como pasivo y sin fondo.
- [ ] La consulta anual funciona y respeta la gestión asignada.
- [ ] Filtrar por Pro-Canastón devuelve el asiento completo de la hoja.
- [ ] Ocultar fondos no altera saldos ni partidas.
- [ ] Exportaciones contienen glosa, correlativo, comprobante y detalle íntegro.
- [ ] Diario, Mayor y Sumas y Saldos concilian para el mismo universo de partidas.
- [ ] Reversiones y ajustes conservan referencias y auditoría.

### Diario — 8. Instrucción de implementación

Revisar primero el código, modelo de datos, plan de cuentas y reportes existentes. Identificar diferencias con esta especificación y reutilizar funcionalidades correctas. No cambiar códigos contables ni reglas de negocio sin validación. Implementar las mejoras con pruebas de regresión y documentar cualquier incompatibilidad o decisión pendiente. Validar con la contadora la nomenclatura, numeración, requisitos formales y tratamiento de fechas antes de aprobar el formato definitivo.

### Diario — 9. UI QUIVO — mejora visual V2

**Prioridad:** reutilizar el design system, componentes, tipografía, iconografía y tokens reales del repositorio QUIVO. No introducir una identidad nueva. La paleta de referencia de esta propuesta (azul #2563EB, azul profundo #16345B, blanco #FFFFFF, azul suave #EFF6FF y gris #F5F6F8) es ilustrativa y debe sustituirse por los tokens oficiales existentes; no se ha verificado el manual de marca.

- Encabezado de página compacto: Contabilidad / Libro Diario; título, gestión, periodo, botones de exportación PDF y Excel con componentes existentes.
- Barra de filtros compacta y plegable; búsqueda por glosa, placa, cuenta y comprobante. Indicadores de asientos, total Debe, total Haber y diferencia.
- Tabla continua, no tarjetas por asiento. Mantener las diez columnas y Fondo al final. Fecha, correlativo, tipo, comprobante y glosa general se muestran una vez por bloque visual (celdas agrupadas o vacías en las continuaciones); exportación plana repite metadatos.
- Alternar color **por asiento completo**, no por fila: asiento impar blanco, par azul muy suave (o gris neutro si el tema oficial lo exige). Todas las partidas y su subtotal comparten el mismo fondo. Añadir separación superior de 2 px y un acento lateral discreto azul en el inicio del bloque. No usar colores para codificar tipos de asiento; el color alterno no tiene significado contable.
- Encabezados oscuros con texto claro si coincide con la UI existente; importes alineados a la derecha, números tabulares, dos decimales, glosa con salto de línea, códigos y correlativos sin truncamiento. Fondo como texto secundario, sin etiquetas de colores arbitrarios.
- Subtotal por asiento en negrita con borde superior; total general destacado con contraste suficiente. No sumar filas de subtotal dos veces.
- Encabezado fijo, desplazamiento horizontal en pantallas estrechas, fijar fecha/correlativo cuando sea viable sin ocultar contenido. Hover y foco accesibles, clic en comprobante para abrir detalle. No depender solo del color: correlativo, separador y subtotal identifican cada bloque.
- En impresión usar tintes discretos, bordes y texto legible incluso en escala de grises; PDF horizontal, encabezados repetidos. En modo oscuro utilizar tokens semánticos del tema y verificar contraste WCAG AA.

###### Referencia CSS conceptual (adaptar al stack existente)

```css
/* Variables ilustrativas: mapear a tokens oficiales QUIVO antes de implementar. */
.journal-group:nth-of-type(odd) { background: var(--journal-surface, #fff); }
.journal-group:nth-of-type(even) { background: var(--journal-alt, #eff6ff); }
.journal-group tr:first-child > td { border-top: 2px solid var(--journal-divider, #d1d5db); }
.journal-group tr:first-child > td:first-child { border-inline-start: 3px solid var(--quivo-accent, #2563eb); }
.journal-subtotal td { font-weight: 600; border-top: 1px solid var(--journal-divider, #d1d5db); }
.journal-amount { text-align: end; font-variant-numeric: tabular-nums; white-space: nowrap; }
```

Usar un `tbody.journal-group` por asiento o un índice de grupo explícito; no alternar por índice de partida. Mantener semántica de tabla y accesibilidad. No cambiar el modelo contable para lograr este efecto visual.

###### Criterios de aceptación adicionales

- [ ] Los tres asientos de la sección 3 se distinguen visualmente por bloques completos alternos.
- [ ] Las seis partidas del primer asiento tienen el mismo fondo, incluido su subtotal.
- [ ] El fondo visual no se confunde con la columna Fondo contable.
- [ ] Los diez campos, incluida glosa completa, permanecen accesibles en escritorio, móvil, PDF y Excel.
- [ ] Los totales siguen siendo Bs 1.150,00 en Debe y Haber; diferencia cero.
- [ ] Se reutilizan tokens y componentes oficiales verificados en el repositorio, sin introducir colores de marca inventados.

### Diario — Exportable formal PDF y Excel

> SINDICATO MIXTO DE TRANSPORTISTAS TIQUIPAYA  
> LIBRO DIARIO — Gestión 2027  
> Del 04/01/2027 al 06/01/2027 — Expresado en bolivianos  
> Consolidado — Todos los fondos, incluidas partidas sin fondo.

PDF: tabla continua de diez columnas del ejemplo, agrupación por asiento completo, glosa íntegra dentro de la tabla, subtotales por asiento, total general y diferencia. No convertir el Diario en comprobantes separados. Repetir encabezados y, cuando un asiento continúe en otra página, su identificación. Fecha de emisión, páginas y firmas si corresponde. No incorporar saldo anterior/final como si fuera Mayor. Excel: hoja formal y, si el exportador lo permite, hoja plana de partidas con metadatos repetidos y sin subtotales; importes numéricos y códigos como texto.

### Diario — Ejemplo complementario para conciliar los tres libros

Añadir al ejemplo de 04/01 los siguientes asientos del 05 y 06 de enero (códigos de gasto ilustrativos; usar los reales).

| Fecha | Asiento | Tipo | Comprobante | Código | Cuenta | Glosa | Debe | Haber | Fondo |
|---|---|---|---|---|---|---|---:|---:|---|
| 05/01/2027 | 000004 | Egreso | EGR-2027-000001 | — | Material de oficina | Pago de material de oficina | 250,00 | — | Administración |
| | | | | 1110109 | Caja de la auxiliar | | — | 250,00 | — |
| | | | | | Subtotal 000004 | | 250,00 | 250,00 | |
| 06/01/2027 | 000005 | Egreso | EGR-2027-000002 | 2140103 | Garantías recibidas | Devolución de garantía | 1.000,00 | — | — |
| | | | | 1110109 | Caja de la auxiliar | | — | 1.000,00 | — |
| | | | | | Subtotal 000005 | | 1.000,00 | 1.000,00 | |
| | | | | | **Total general de los cinco asientos (04–06/01)** | | **2.400,00** | **2.400,00** | |

La apertura ilustrativa de Caja 5.000 D y Patrimonio 5.000 A es anterior al 04/01; no se añade a los movimientos de este Diario.

## 6. Libro Mayor — sistema
### Mayor — Encabezado y filtros
- Sindicato Mixto de Transportistas Tiquipaya — LIBRO MAYOR.
- Gestión contable, periodo desde/hasta, moneda (Bs).
- Código y denominación de la cuenta o subcuenta seleccionada; naturaleza esperada según el plan de cuentas.
- Filtros: cuenta/subcuenta, gestión, fechas y fondo (todos, específico o sin fondo). Búsqueda por glosa, asiento o comprobante, si es compatible con la implementación existente.
- Permitir consultar la gestión completa; no imponer límites mensuales arbitrarios. Reutilizar paginación y exportación existentes.
- Resumen: saldo anterior, total Debe, total Haber y saldo final, indicando D/A cuando corresponda.

### Mayor — Tabla completa — ejemplo ilustrativo
**Cuenta:** 1110109 — Caja de la auxiliar · **Naturaleza:** Deudora

**Gestión:** 2027 · **Periodo:** 04/01/2027–06/01/2027 · **Moneda:** BOB

| Fecha contable | N.º asiento | N.º comprobante | Glosa | Debe (Bs) | Haber (Bs) | Saldo (Bs) | D/A | Fondo |
|---|---|---|---|---:|---:|---:|:---:|---|
| | | | SALDO ANTERIOR AL PERIODO | | | 5.000,00 | D | — |
| 04/01/2027 | 000001 | ING-2027-000001 | Venta de hoja de ruta, semana 2, placa 1234-ABC | 90,00 | — | 5.090,00 | D | — |
| 04/01/2027 | 000002 | ING-2027-000002 | Cobro de cuota sindical, placa 5678-DEF | 60,00 | — | 5.150,00 | D | — |
| 04/01/2027 | 000003 | ING-2027-000003 | Recepción de garantía de alquiler | 1.000,00 | — | 6.150,00 | D | — |
| 05/01/2027 | 000004 | EGR-2027-000001 | Pago de material de oficina | — | 250,00 | 5.900,00 | D | — |
| 06/01/2027 | 000005 | EGR-2027-000002 | Devolución de garantía de alquiler | — | 1.000,00 | 4.900,00 | D | — |
| | | | **TOTAL MOVIMIENTOS Y SALDO FINAL** | **1.150,00** | **1.250,00** | **4.900,00** | **D** | |

D = deudor; A = acreedor; saldo cero = sin naturaleza de saldo. Los códigos, fechas y valores son ilustrativos; conservar los códigos reales del sistema. No sumar la columna de saldos acumulados. El saldo anterior no integra los totales de movimientos del periodo.

#### Ejemplo de cuenta acreedora
**2140103 — Garantías recibidas**

| Fecha | Asiento | Comprobante | Glosa | Debe | Haber | Saldo | D/A | Fondo |
|---|---|---|---|---:|---:|---:|:---:|---|
| | | | Saldo anterior | | | 0,00 | — | — |
| 04/01/2027 | 000003 | ING-2027-000003 | Recepción de garantía | — | 1.000,00 | 1.000,00 | A | — |
| 06/01/2027 | 000005 | EGR-2027-000002 | Devolución de garantía | 1.000,00 | — | 0,00 | — | — |
| | | | **Totales y saldo final** | **1.000,00** | **1.000,00** | **0,00** | **—** | |

### Mayor — Lógica de cálculo
Usar una representación firmada coherente con la implementación existente: saldo firmado = saldo anterior firmado + Debe − Haber. Positivo = deudor; negativo = acreedor. Mostrar valor absoluto y D/A por separado. No invertir el signo dos veces. La naturaleza esperada proviene del plan de cuentas, incluidas cuentas regularizadoras.

Calcular el saldo anterior con los movimientos contabilizados previos al inicio del periodo, incluyendo apertura cuando sea anterior al rango, sin duplicarla. Si la apertura cae dentro del rango, mostrarla como movimiento del periodo. Respetar la gestión asignada y la fecha contable configuradas, incluyendo la regla operativa de hojas de 2027 cobradas desde el 28/12/2026; no redefinir fechas ni reglas existentes. Orden estable por fecha contable, correlativo de asiento y orden de partida. Calcular saldos antes de paginar. Usar precisión monetaria decimal existente, no aritmética binaria imprecisa.

Ejemplo de consulta de marzo: apertura 5.000 + neto enero 2.000 − neto febrero 500 = saldo anterior 6.500; Debe marzo 3.000 − Haber marzo 1.000 = saldo final 8.500.

### Mayor — Fondos
Fondo es la última columna, opcionalmente ocultable; dimensión analítica complementaria, no cuenta independiente ni movimiento adicional. Mostrar el fondo registrado en cada partida, sin inventar asignaciones. Caja única y garantías pueden no llevar fondo. No convertir NULL en Bolsa Común. Si se filtra por fondo, aplicar el mismo criterio al saldo anterior y a los movimientos; identificar el resultado como consulta analítica parcial, no saldo global de Caja. Si se usa búsqueda textual, no recalcular el saldo contable omitiendo movimientos intermedios: conservar el saldo cronológico o identificar explícitamente una vista parcial. No cambiar la distribución de fondos ni los asientos de origen.

### Mayor — Avisos y trazabilidad
- El Debe y Haber del Mayor individual no tienen obligación de coincidir. Su diferencia determina el saldo.
- Saldo contrario a la naturaleza esperada: advertencia de revisión, no error automático; cero es neutral. Señalar también movimientos intermedios contrarios cuando corresponda.
- Operaciones sin asiento: mantener el aviso de libro incompleto en pantalla, PDF y Excel, según los controles existentes.
- Descuadre global: corresponde al Diario completo o Balance de Comprobación completo, no al Mayor individual ni a una selección analítica parcial.
- Desde el movimiento, abrir el asiento específico del Diario mediante su identificador existente, conservando contexto cuando sea posible. Desde Sumas y Saldos, consultar el Mayor de la cuenta con el mismo periodo. No reconstruir la navegación ni los módulos relacionados.


### Mayor — Exportable Mayor — PDF y Excel
Ejemplo de encabezado formal:

> SINDICATO MIXTO DE TRANSPORTISTAS TIQUIPAYA  
> LIBRO MAYOR — Gestión 2027  
> Del 04/01/2027 al 06/01/2027 — Expresado en bolivianos  
> 1110109 — Caja de la auxiliar — Naturaleza esperada: deudora  
> Alcance: consolidado, incluye partidas sin fondo.

Reproducir la tabla completa anterior, con saldo anterior como primera fila, total Debe/Haber y saldo final identificado D/A al cierre. No sumar saldos acumulados. Pie: emisión, página, leyenda D/A y firmas si corresponden. Si el exportador actual admite varias cuentas, cada una tendrá sección y saldos independientes; no mezclar acumulados. Excel: hoja formal por cuenta y, si es viable, hoja plana de partidas con código/nombre repetidos, fecha, asiento, comprobante, glosa, Debe, Haber, saldo, D/A y fondo. No exigir exportación múltiple nueva fuera del alcance.

### Mayor — Presentación UI/UX QUIVO
Reutilizar tokens, tipografías, componentes, modo oscuro y estilos oficiales del repositorio. Los siguientes colores son únicamente referencias visuales no verificadas: azul #2563EB, encabezado azul profundo #16345B, blanco #FFFFFF, azul tenue #EFF6FF, gris suave #F5F6F8.

- Encabezado de tabla fijo, oscuro; acciones principales con acento azul corporativo.
- Alternar blanco y azul tenue por grupo de partidas del mismo asiento, no separar visualmente partidas relacionadas. Si un asiento aparece una sola vez, equivale a alternar por movimiento.
- Saldo anterior en gris suave; saldo acumulado seminegrita; saldo final destacado y fila de totales oscura.
- Importes alineados a la derecha, dos decimales y cifras tabulares; glosa legible y con ajuste de línea.
- Fondo al final; D/A explícito y advertencias con texto/icono, no solo color.
- Desplazamiento horizontal en pantallas pequeñas, sin ocultar información obligatoria.
- PDF horizontal cuando sea necesario, encabezados repetidos y numeración; Excel con columnas completas y valores monetarios numéricos. Exportar el periodo consultado, no solo la página visible. Conservar estilos de impresión existentes cuando sean adecuados.

## 7. Sumas y Saldos — sistema
Balance de Comprobación jerárquico, respetando Clase → Grupo → Subgrupo → Familia → Cuenta → Subcuenta. Selector «Hasta el nivel», expandir/contraer, ocultar cuentas sin saldo ni movimientos, gestión, fechas, fondo. Reutilizar controles existentes. Mostrar código y nombre, seis columnas monetarias agrupadas: saldo anterior D/A, movimientos Debe/Haber, saldo final D/A. No colocar Fondo como columna fija consolidada: filtro o desglose analítico opcional. Acceso al Mayor desde cuentas de movimiento si el vínculo existe.

### 7.0 Presentación web e ítems
Ruta Contabilidad / Libros contables / Sumas y Saldos. Título y entidad; botones PDF y Excel existentes; filtros gestión, desde, hasta, fondo, nivel; expandir/contraer y ocultar cuentas sin saldo ni movimientos. Cuatro indicadores: total Debe, total Haber, saldo final deudor y acreedor. Tabla de doble encabezado, indentación por seis niveles, clase azul más intenso, grupo azul suave, subgrupo azul muy tenue, familia gris, cuenta/subcuenta blanca; totales azul profundo. Mostrar comprobación y diferencias al pie. El clic en cuenta de movimiento abre Mayor con el mismo periodo; los agrupadores se expanden.

### 7.1 Ejemplo formal web/PDF (ramas abreviadas)
> SINDICATO MIXTO DE TRANSPORTISTAS TIQUIPAYA  
> BALANCE DE COMPROBACIÓN — SUMAS Y SALDOS  
> Gestión 2027 — Del 04/01/2027 al 06/01/2027  
> Expresado en bolivianos — Consolidado, incluye sin fondo — Hasta subcuenta

| Código | Cuenta contable | Anterior D | Anterior A | Debe | Haber | Final D | Final A |
|---|---|---:|---:|---:|---:|---:|---:|
| 1 | **ACTIVO** | 5.000 | 0 | 1.150 | 1.250 | 4.900 | 0 |
| 1.1 | Activo corriente | 5.000 | 0 | 1.150 | 1.250 | 4.900 | 0 |
| 1.1.1 | Disponibilidades | 5.000 | 0 | 1.150 | 1.250 | 4.900 | 0 |
| 1.1.1.01 | Caja | 5.000 | 0 | 1.150 | 1.250 | 4.900 | 0 |
| 1110109 | Caja de la auxiliar | 5.000 | 0 | 1.150 | 1.250 | 4.900 | 0 |
| 2 | **PASIVO** | 0 | 0 | 1.000 | 1.000 | 0 | 0 |
| 2140103 | Garantías recibidas | 0 | 0 | 1.000 | 1.000 | 0 | 0 |
| 3 | **PATRIMONIO** | 0 | 5.000 | 0 | 0 | 0 | 5.000 |
| 4 | **INGRESOS** | 0 | 0 | 0 | 150 | 0 | 150 |
| 4110101 | Venta de hojas | 0 | 0 | 0 | 90 | 0 | 90 |
| 4120101 | Cuota sindical | 0 | 0 | 0 | 60 | 0 | 60 |
| 5 | **GASTOS** | 0 | 0 | 250 | 0 | 250 | 0 |
| — | Material de oficina | 0 | 0 | 250 | 0 | 250 | 0 |
| | **TOTAL GENERAL** | **5.000** | **5.000** | **2.400** | **2.400** | **5.150** | **5.150** |

Códigos ilustrativos, no sustituir plan real. En implementación mostrar dos decimales y todos los niveles seleccionados, sin saltos artificiales. Ejemplo adicional de jerarquía: Activo / Activo corriente / CxC / CxC socios / Deudas por vehículo / subcuenta placa-propietario. No crear códigos ni cuentas para ilustrar la UI.

### 7.2 Cálculo y agregación
Por cada cuenta de movimiento calcular saldo firmado anterior y final; separar D = max(saldo,0), A = max(-saldo,0). En agrupadores sumar separadamente las seis columnas de las cuentas de movimiento descendientes, sin compensar saldos deudores y acreedores entre cuentas. Ejemplo: subcuentas con 100 D y 40 A muestran subtotal 100 D y 40 A, no solo 60 D. Si se admiten movimientos directos en una cuenta padre, incluirlos una sola vez según modelo existente. Totales generales desde partidas/cuentas de movimiento únicas, no sumando filas visibles con subtotales. Expandir, contraer y cambiar nivel no altera totales del mismo alcance.

Validar tres igualdades en reporte completo: anterior D=A; Debe=Haber; final D=A. En filtros parciales por fondo/cuenta, diferencias pueden ser normales: aviso informativo, no error global. No forzar contrapartidas ni cuadrar artificialmente. Cuadrar no garantiza ausencia de omisiones. Si el sistema solo etiqueta una partida del asiento con fondo, el filtro analítico no equivale a balance independiente de ese fondo.

### 7.3 Exportables
PDF: encabezado formal anterior, doble encabezado de tabla (tres bloques monetarios), jerarquía seleccionada completa, subtotales, totales generales, diferencias de comprobación, nota de alcance parcial si corresponde, emisión/página y firmas según control interno. No depender del estado visual de filas contraídas: indicar si exporta nivel seleccionado o vista visible; preferir nivel seleccionado completo. Excel: hoja formal jerárquica y hoja plana de cuentas de movimiento sin subtotales duplicados si es viable. Incluir metadatos del filtro. No sumar ambas hojas. No introducir un segundo motor de cálculo.

## 8. Pruebas de aceptación y regresión
- [ ] Mayor de la cuenta Caja del ejemplo: saldo 4.900 D, Debe 1.150, Haber 1.250; sin error por diferencia individual.
- [ ] Garantías: Haber 1.000, Debe 1.000, saldo cero; sin fondo y sin ingreso propio.
- [ ] Sumas y Saldos: anteriores 5.000/5.000, movimientos 2.400/2.400, finales 5.150/5.150.
- [ ] Subcuentas mixtas D/A no se compensan en subtotales; sin duplicidad al expandir o cambiar nivel.
- [ ] Saldo anterior en rangos parciales, apertura dentro/fuera del rango, gestión completa y operaciones 28–31/12/2026 asignadas a 2027 según regla vigente.
- [ ] Orden y saldos estables entre páginas; búsqueda no altera silenciosamente saldos; filtros parciales identificados.
- [ ] Diario: cinco asientos completos, 2.400/2.400; filtro Pro-Canastón devuelve asiento completo; subtotales no duplicados.
- [ ] PDF/Excel coinciden con web para mismos datos y alcance; fechas explícitas, moneda, glosas completas, códigos, totales y paginación; Excel numérico.
- [ ] UI azul oficial reutilizada, contraste, jerarquía y agrupación legibles; impresión monocroma.
- [ ] Pruebas existentes sin regresión; no cambiar generación de asientos, cobros, permisos ni otros módulos.

## 9. Entrega esperada
Presentar diagnóstico de lo que ya cumple, cambios mínimos por reporte, archivos afectados, pruebas y evidencias de web/PDF/Excel, diferencias pendientes y decisiones que requieran aprobación. No implementar ampliaciones opcionales sin evaluar compatibilidad. Validar con contadora criterios de firmas, saldos iniciales, requisitos locales. La paleta exacta y códigos deben verificarse en repositorio; no se ha inspeccionado el código en esta especificación.
