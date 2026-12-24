# QUIVO — Especificación funcional del Libro Diario

**Proyecto:** Sistema Contable Integral — Sindicato Mixto de Transportistas Tiquipaya  
**Estado:** Propuesta para implementación y validación con la contadora.

## 1. Objetivo

Implementar un Libro Diario cronológico, continuo, tabular y auditable. No presentar cada asiento como una tarjeta o comprobante independiente. Mantener la partida doble y añadir Fondo como dimensión analítica complementaria, en la última columna. Las NIIF no prescriben un formato único de Libro Diario.

## 2. Encabezado del reporte

- Sindicato Mixto de Transportistas Tiquipaya.
- LIBRO DIARIO.
- Gestión contable, periodo consultado y moneda (bolivianos).
- Numeración de páginas en impresión.

## 3. Ejemplo completo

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

## 4. Datos y arquitectura

### Encabezado del asiento

- Identificador interno, número correlativo, gestión, fecha contable, fecha y hora real de registro.
- Tipo (ingreso, egreso, traspaso, ajuste, apertura, cierre, traspaso de plan de cuentas/reclasificación), número de comprobante, glosa general.
- Módulo y operación de origen, documento de respaldo, usuario responsable, autorización cuando corresponda, estado y referencia al asiento original en correcciones.

### Partidas

- Identificador de cuenta o subcuenta de movimiento, código y denominación.
- Debe, Haber, glosa particular opcional, `fondo_id` nullable y referencia a socio, vehículo o tercero cuando corresponda.
- Usar importes decimales exactos, no flotantes binarios.

Fondo no es una cuenta adicional ni un movimiento de dinero independiente. Debe persistirse en las partidas correspondientes, conservar su historial y permitir informes analíticos. Una garantía recibida aumenta Caja y Pasivo, no ingresos ni fondos. No asignar automáticamente Bolsa Común a partidas sin fondo. El tipo Ingreso del comprobante identifica una entrada de efectivo, no necesariamente un ingreso contable.

## 5. Interfaz y filtros

- Tabla continua con las diez columnas del ejemplo, encabezados fijos, agrupación visual por asiento y acceso al comprobante original.
- Filtros: gestión, fecha inicial/final, tipo, cuenta/subcuenta, fondo (incluido sin fondo), comprobante y búsqueda por glosa, placa o socio.
- Consultar desde un día hasta la gestión completa, sin límite artificial de 31 días. Considerar la regla de gestión 2027 para hojas cobradas del 28 al 31 de diciembre de 2026; distinguir fecha real, fecha contable, gestión y semana operativa.
- Si una partida coincide con un filtro, mostrar el asiento completo. Los totales del Diario filtrado deben sumar los asientos completos incluidos; un informe por fondo puede mostrar importes analíticos por separado, claramente identificados.
- Vista resumida opcional para partidas de la misma cuenta distribuidas entre fondos; vista detallada disponible siempre. Ocultar la columna Fondo no modifica los datos.
- Paginación sin dividir asientos en la interfaz; en impresión, repetir encabezados y señalar continuaciones si un asiento excede una página.
- PDF horizontal y Excel. En Excel repetir fecha, asiento, tipo, comprobante y glosa general en cada partida para permitir filtros; evitar que subtotales se confundan con partidas al procesar datos (hoja de datos plana y hoja de presentación, si corresponde).

## 6. Integridad y auditoría

- Debe = Haber por asiento; cada partida tiene un importe positivo en un solo lado.
- Solo contabilizar en cuentas habilitadas para movimiento.
- Asientos contabilizados inmutables; corregir mediante reversión o ajuste trazable.
- Bloquear periodos cerrados salvo reapertura autorizada.
- Evitar duplicidad de contabilización de operaciones de origen; registrar de forma atómica.
- Actualizar Diario, Mayor y Sumas y Saldos a partir de las mismas partidas contabilizadas, sin proceso separado de mayorización.
- Cuentas vinculadas a módulos operativos: impedir asientos manuales libres, pero permitir ajustes controlados que mantengan consistencia entre módulo y Mayor.

## 7. Criterios de aceptación para el desarrollador y su IA

- [ ] El ejemplo genera tres asientos y totales Debe/Haber de Bs 1.150,00.
- [ ] La hoja de Bs 90 distribuye 57/18/3/6/6 sin duplicar el ingreso.
- [ ] La garantía de Bs 1.000 se registra como pasivo y sin fondo.
- [ ] La consulta anual funciona y respeta la gestión asignada.
- [ ] Filtrar por Pro-Canastón devuelve el asiento completo de la hoja.
- [ ] Ocultar fondos no altera saldos ni partidas.
- [ ] Exportaciones contienen glosa, correlativo, comprobante y detalle íntegro.
- [ ] Diario, Mayor y Sumas y Saldos concilian para el mismo universo de partidas.
- [ ] Reversiones y ajustes conservan referencias y auditoría.

## 8. Instrucción de implementación

Revisar primero el código, modelo de datos, plan de cuentas y reportes existentes. Identificar diferencias con esta especificación y reutilizar funcionalidades correctas. No cambiar códigos contables ni reglas de negocio sin validación. Implementar las mejoras con pruebas de regresión y documentar cualquier incompatibilidad o decisión pendiente. Validar con la contadora la nomenclatura, numeración, requisitos formales y tratamiento de fechas antes de aprobar el formato definitivo.

## 9. UI QUIVO — mejora visual V2

**Prioridad:** reutilizar el design system, componentes, tipografía, iconografía y tokens reales del repositorio QUIVO. No introducir una identidad nueva. La paleta de referencia de esta propuesta (amarillo #FACC15, oscuro #202124, blanco #FFFFFF, amarillo suave #FFFBEB y gris #F5F6F8) es ilustrativa y debe sustituirse por los tokens oficiales existentes; no se ha verificado el manual de marca.

- Encabezado de página compacto: Contabilidad / Libro Diario; título, gestión, periodo, botones de exportación PDF y Excel con componentes existentes.
- Barra de filtros compacta y plegable; búsqueda por glosa, placa, cuenta y comprobante. Indicadores de asientos, total Debe, total Haber y diferencia.
- Tabla continua, no tarjetas por asiento. Mantener las diez columnas y Fondo al final. Fecha, correlativo, tipo, comprobante y glosa general se muestran una vez por bloque visual (celdas agrupadas o vacías en las continuaciones); exportación plana repite metadatos.
- Alternar color **por asiento completo**, no por fila: asiento impar blanco, par amarillo muy suave (o gris neutro si el tema oficial lo exige). Todas las partidas y su subtotal comparten el mismo fondo. Añadir separación superior de 2 px y un acento lateral discreto amarillo en el inicio del bloque. No usar colores para codificar tipos de asiento; el color alterno no tiene significado contable.
- Encabezados oscuros con texto claro si coincide con la UI existente; importes alineados a la derecha, números tabulares, dos decimales, glosa con salto de línea, códigos y correlativos sin truncamiento. Fondo como texto secundario, sin etiquetas de colores arbitrarios.
- Subtotal por asiento en negrita con borde superior; total general destacado con contraste suficiente. No sumar filas de subtotal dos veces.
- Encabezado fijo, desplazamiento horizontal en pantallas estrechas, fijar fecha/correlativo cuando sea viable sin ocultar contenido. Hover y foco accesibles, clic en comprobante para abrir detalle. No depender solo del color: correlativo, separador y subtotal identifican cada bloque.
- En impresión usar tintes discretos, bordes y texto legible incluso en escala de grises; PDF horizontal, encabezados repetidos. En modo oscuro utilizar tokens semánticos del tema y verificar contraste WCAG AA.

### Referencia CSS conceptual (adaptar al stack existente)

```css
/* Variables ilustrativas: mapear a tokens oficiales QUIVO antes de implementar. */
.journal-group:nth-of-type(odd) { background: var(--journal-surface, #fff); }
.journal-group:nth-of-type(even) { background: var(--journal-alt, #fffbeb); }
.journal-group tr:first-child > td { border-top: 2px solid var(--journal-divider, #d1d5db); }
.journal-group tr:first-child > td:first-child { border-inline-start: 3px solid var(--quivo-accent, #facc15); }
.journal-subtotal td { font-weight: 600; border-top: 1px solid var(--journal-divider, #d1d5db); }
.journal-amount { text-align: end; font-variant-numeric: tabular-nums; white-space: nowrap; }
```

Usar un `tbody.journal-group` por asiento o un índice de grupo explícito; no alternar por índice de partida. Mantener semántica de tabla y accesibilidad. No cambiar el modelo contable para lograr este efecto visual.

### Criterios de aceptación adicionales

- [ ] Los tres asientos de la sección 3 se distinguen visualmente por bloques completos alternos.
- [ ] Las seis partidas del primer asiento tienen el mismo fondo, incluido su subtotal.
- [ ] El fondo visual no se confunde con la columna Fondo contable.
- [ ] Los diez campos, incluida glosa completa, permanecen accesibles en escritorio, móvil, PDF y Excel.
- [ ] Los totales siguen siendo Bs 1.150,00 en Debe y Haber; diferencia cero.
- [ ] Se reutilizan tokens y componentes oficiales verificados en el repositorio, sin introducir colores de marca inventados.
