# Evaluación contable y financiera — Sindicato Mixto de Transportistas Tiquipaya

| | |
|---|---|
| Proyecto | Sistema Contable Integral (cotización QV-TIQ-CONT-2026-11) |
| Cliente | Sindicato Mixto de Transportistas Tiquipaya (SMTT) |
| Emisor | QUIVO / Barnowl S.R.L. — Dirección técnica |
| Fecha | 9 de diciembre de 2026 |
| Estado | Propuesta para revisión interna (CEO, contadora) |
| Fuentes | Chat del equipo (22-nov → 9-dic), capítulos 1–9 de formación, backlog de la pasante, revisión del CEO v2.0 (8-dic), formatos y reportes del sistema actual, informe financiero SMTT, capturas de Contabilidad Visual, mapeo de operaciones de caja, catálogo de conceptos de ingreso |

> Este documento evalúa el problema desde la contabilidad y las finanzas, antes de hablar de software. Las cifras del sindicato son las que figuran en sus propios documentos; donde no cuadran, se dice.

---

## 1. Qué es la entidad, en términos contables

| Rasgo | Evidencia | Consecuencia para el sistema |
|---|---|---|
| Entidad sin fines de lucro (sindicato de transporte), resultado = **excedente/déficit** | Caps. 4 y 7; informe SMTT | EEFF con terminología de excedente; patrimonio institucional, no capital |
| **Recaudación masiva en efectivo** | 25.319 hojas (2024) y 26.942 hojas (2025) a Bs 90 ≈ Bs 2,3–2,4 M/año; ingresos totales Bs 3.327.488 (2024) y Bs 3.729.728 (2025 → 15-ene-2026) | El riesgo dominante es la **custodia del efectivo**: arqueos, cajas separadas, numeración sin saltos, idempotencia |
| **Fondos de terceros**: ahorro voluntario de afiliados y garantías de departamentos (pasivos claros); cuota mortuoria y excedentes de cooperativa (clasificación a definir, DEC-16) | Recibo AH Nº 15904 (Bs 10, código 40000); reporte de ahorro con importes de Bs 10 a 110; arqueo con "cuota mortuorio" Bs 7.000; mapeo de caja (garantía 2120102) | Los fondos de terceros son **pasivos**, no ingresos. Auxiliar por persona obligatorio y conciliado con la cuenta de control |
| **Centros de costo / fondos con destino** | Informe SMTT: Administración, Pro-Canastón, Pro-Deporte, Pro-Festividad, FAS; conceptos "pro-canastón" Bs 140 y Bs 200 | La rendición a las bases es **por fondo**. Sin esa dimensión el sistema no produce el informe que el sindicato realmente presenta |
| **Patrimonio inmobiliario relevante** | Terrenos y edificaciones ≈ Bs 13,9 M de un activo total de Bs 14.870.212,21 | Módulo de activos fijos con avalúos; depreciación solo de edificaciones/equipo (terrenos no se deprecian) |
| **Moneda extranjera real** | Préstamos por pagar $us 38.000 con vencimientos jul/ago-2026 según el informe (a la fecha ya vencidos: confirmar si se pagaron, reprogramaron o están en mora, DEC-17); CxC socios M/E; caja $us 60 | Registro bimonetario, tipo de cambio por operación, diferencia de cambio y reexpresión al cierre |
| **Personal pequeño** | Contadora + auxiliar; un supervisor firma los arqueos | La separación de funciones clásica no es posible: se compensa con **bitácora, controles automáticos y revisión posterior** (cap. 8) |

## 2. Cómo opera hoy (ciclo real observado)

1. **Ventanilla**: el afiliado paga hoja de ruta semanal (Bs 90, serie HR, con línea, placa y semana) y, aparte, ahorro voluntario (serie AH, recibo propio). Otros cobros (frecuencia radio móvil, cambio de herramienta, reposición, materiales) salen en serie MV. Los reportes del 3-nov-2026 muestran 124 hojas (Bs 11.160) en un solo día.
2. **Egresos de caja**: bonos de cumpleaños (Bs 200), servicios (tiqueos Bs 400), fotocopias, etc., con recibo de egreso (correlativo ~1.500–1.711).
3. **Cierre diario**: "Reporte General de Ingresos y Egresos" (saldo efectivo del día), "Reporte de Ahorro" (caja de ahorro separada) y arqueo por denominación con responsable de caja y supervisor.
4. **Contabilidad**: la contadora usa Contabilidad Visual (VFP + SQL Server 2005), con mapeo "operación de caja → cuenta" (p. ej. sueldos 6110101, bono de cumpleaños 6115005, impuestos 21304). Declaró al CEO problemas graves en **cuentas por cobrar y por pagar**.
5. **Rendición**: informe financiero a las bases con saldos de efectivo, CxP, ingresos-egresos por mes, análisis de hojas por centro de costo y balance general.

## 3. Diagnóstico profesional

### 3.1 Lo que el sindicato necesita, ordenado por riesgo

| # | Necesidad | Por qué es prioritaria | Riesgo si falla |
|---|---|---|---|
| 1 | Cobro único, recibo correlativo, efecto automático en caja, kardex y contabilidad | Es el 90 % del volumen | Faltantes no explicables, doble cobro, recibos perdidos |
| 2 | Dos cajas físicas (ingresos y ahorro) × dos monedas con arqueo independiente | Confirmado por el CEO el 3-dic | Mezclar dinero de terceros con recursos propios |
| 3 | Ahorro por afiliado conciliado con la cuenta general | El ahorro es pasivo exigible al cierre anual | Devolver más (o menos) de lo debido; conflicto con afiliados |
| 4 | Kardex anual de hojas por vehículo (mínimo 48), con regularización al cierre | Regla principal del sindicato | Cobros indebidos o deuda no reconocida |
| 5 | CxC y CxP con identidad, origen, pagos parciales y antigüedad | Dolor declarado de la contadora; CxP en USD con vencimiento | Pagos duplicados, deudas olvidadas, intereses |
| 6 | Libros y EEFF derivados de los mismos asientos | Hoy los totales no cuadran (ver 3.2) | Informes no defendibles ante las bases o un auditor |
| 7 | Informe económico por fondo/centro de costo | Es lo que realmente se rinde | El sistema "contable" no sirve para la asamblea |
| 8 | Planillas con parámetros normativos por vigencia | Incluida en cotización; nivelación al salario mínimo recomendada en el informe | Contingencias laborales (aguinaldo, indemnización) |

### 3.2 Integridad de la información actual (evidencia)

El propio informe financiero SMTT contiene diferencias que un sistema de partida doble no permitiría:

- Ingresos 2025 + enero 2026: la suma de los meses es Bs 103,73 menor que el total impreso (3.729.728,38).
- Fila "Administración" del análisis por centro de costo: egresos Bs 4.248.943,37 en la tabla y Bs 3.811.932,26 en la gráfica; la diferencia (Bs 437.011,11) es exactamente el egreso de enero 2026.
- Canastón 2024: componentes que suman Bs 428.524,55 frente a Bs 386.999,06 en la comparación de CxP (el total general sí cuadra).
- Reporte de caja del 3-nov: dos pagos "fotocopias del informe" al mismo beneficiario el mismo día (Bs 1.470 y Bs 1.540). Puede ser legítimo, pero hoy nada lo alerta.

Conclusión: el nuevo sistema debe hacer que los reportes **no puedan** discrepar de los libros: todos los reportes salen de los mismos asientos, y los auxiliares concilian con el mayor por construcción.

### 3.3 Distinción "financiero vs económico" (pedido del CEO)

| Informe | Base | Pregunta que responde | Usuario |
|---|---|---|---|
| Reporte de caja / ingresos-egresos / ahorro | **Percibido** (efectivo) | ¿Cuánto entró y salió, y cuánto hay? | Contadora, diario |
| Informe económico a las bases por fondo | Percibido, por centro de costo | ¿Cuánto recaudó y gastó cada fondo? | Directiva, asamblea |
| Estado de Resultados | **Devengado** | ¿Hubo excedente o déficit? | Contadora, auditor |
| Balance General | Saldos a la fecha de corte | ¿Qué se tiene y qué se debe? | Directiva, auditor |
| Estado de Flujo de Efectivo | Clasificación operación/inversión/financiamiento | ¿De dónde vino y a dónde fue el efectivo? | Contadora, auditor |

El MVP debe reproducir primero los reportes de base percibida que la contadora usa a diario; los EEFF devengados vienen después, sobre los mismos asientos.

## 4. Hallazgos que ningún backlog previo cubre

1. **Centros de costo / fondos**: dimensión obligatoria en cada línea de asiento y en las reglas de cada concepto (p. ej. pro-canastón → fondo Canastón).
2. **Catálogo de conceptos de cobro (~104 códigos)**, no "cinco operaciones": hoja de ruta (90), derecho de trabajo (60), seguro social (10), aporte de ahorro (10), frecuencia radio móvil (54), cuota sindical (60), pro-canastón (140), afiliación camionetas (750), certificaciones (100), alquiler lavadero (1.000), garantía de departamento (800), panters y letreros por línea, etc. Cada concepto con tarifa por vigencia, regla contable, fondo y rol habilitado.
3. **Numeración correlativa por serie que continúa la del sistema actual** (HR ≈ 18.705, AH ≈ 15.904, MV ≈ 3.441, egresos ≈ 1.711), sin saltos y con anulados visibles. Monto en letras en el recibo ("DIEZ 00/100 Bs").
4. **Moneda extranjera completa**: tipo de cambio por operación, diferencia de cambio realizada al pagar, reexpresión de saldos M/E al cierre.
5. **Tributario**: los capítulos se declaran "sin impuestos". El sindicato paga servicios a personas sin factura (p. ej. "servicios de controles y tiqueos" Bs 400) y alquila inmuebles. Deben definirse con la contadora las retenciones y los impuestos aplicables (IUE/IT por pagos a no facturadores, IVA/IT por alquileres y ventas, obligación de facturar). **No verificado** en la normativa vigente: queda como decisión pendiente TAX-00; el motor de reglas debe admitir líneas de impuesto sin rediseño.
6. **Conceptos que no son ingreso ordinario**: el préstamo al afiliado (1120602) es un **activo** (CxC); las garantías de departamentos son pasivo. La cuota mortuoria, los excedentes de la cooperativa Loyola, el pro-canastón, el seguro social y las afiliaciones pueden ser ingreso restringido, pasivo o patrimonio según el reglamento, que no se recibió. La contadora define el tipo de cada concepto (DEC-16).
7. **Momento del go-live**: el 28-dic coincide con el cierre de gestión (devolución anual de ahorros, regularización de hojas, aguinaldos). Arrancar a mitad del cierre multiplica el riesgo. Ver 5.
8. **Gestión del sindicato**: el informe usa periodos 15-ene → 15-ene (periodo de directiva). La gestión contable probablemente es año calendario. Confirmar: afecta el mínimo de 48 hojas y el cierre del kardex.
9. **Multi-sindicato**: el CEO no descarta otros sindicatos. El modelo debe aislar datos por organización desde el inicio.
10. **Seguridad**: credenciales del sistema actual circularon por WhatsApp. Se rotan al migrar y no se versionan.

## 5. Recomendación de puesta en marcha

| Opción | Descripción | Veredicto |
|---|---|---|
| A. Reemplazo total el 28-dic | La contadora deja el sistema actual y registra todo en el nuevo, incluido el cierre 2026 | **No recomendado**: cierre, devolución de ahorros y migración simultáneos, sin red |
| B. **Dos cortes + corrida en paralelo** | **28-dic, corte operativo**: ventanilla, cajas, arqueos, egresos y reportes diarios en el sistema nuevo, con afiliados, ahorro por afiliado, kardex 2026, stock y correlativos migrados. **1-ene-2027, corte contable**: apertura con saldos al 31-dic provisionales; ajuste de apertura cuando la contadora cierre 2026. Las operaciones del 28 al 31-dic pasan al sistema actual como asiento resumen diario, que también sirve para comparar saldos durante 2–4 semanas | **Recomendado** |
| C. Postergar todo a febrero | Más seguro, incumple el compromiso | Solo si falla el corte operativo |

Por qué dos cortes: no se puede aprobar un balance de apertura antes de que termine la gestión que se cierra, y la ventanilla no puede esperar a ese cierre.

**Regla de corte**: si al 20-dic no está aprobado el plan de cuentas del go-live (exportación del plan vigente de Contabilidad Visual, DEC-01), el corte contable se mueve a febrero y la contabilidad sigue en el sistema actual alimentada por el resumen diario. El corte operativo del 28-dic no depende de eso.

**Decisiones que deben llegar antes del 13-dic** porque condicionan el esquema de datos: unidad del kardex (vehículo o puesto) y gestión (DEC-05), regla de regularización (DEC-04), fondos autobalanceados o centros de costo (DEC-13), fecha de devolución de ahorros (DEC-14) y tratamiento tributario mínimo (TAX-00).

## 6. Criterio de aceptación contable global

- La simulación integral del capítulo 9 se reproduce exactamente (Debe = Haber = Bs 52.970; saldos Bs 39.270; excedente Bs 2.070; activo Bs 33.520; pasivo Bs 1.650; patrimonio Bs 31.870).
- Pruebas T01–T14 de la revisión del CEO v2.0 pasan en servidor.
- Un día real del sistema actual (p. ej. 3-nov-2026: caja de ingresos con ingresos Bs 12.454,50, egresos Bs 4.410 y saldo efectivo Bs 8.044,50; caja de ahorro Bs 2.040, por separado) se reproduce en el nuevo.
- Auxiliares de ahorro, CxC, CxP e inventario = cuenta de control al mismo corte.

## 7. No verificado

- Normativa tributaria y laboral boliviana 2026 (tasas, topes, salario mínimo): a validar con la contadora.
- Acceso al servicio web de indicadores del BCB (tipo de cambio, UFV): pendiente de spike técnico.
- Reglamento interno del sindicato (exenciones, regularización, devolución de ahorro): no recibido.
