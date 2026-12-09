# Evaluación del backlog — pasante vs. revisión del CEO vs. corrección senior

| | |
|---|---|
| Documentos evaluados | (1) `Backlog_Sistema_Contable_Sindicato_120.docx` — pasante, 7-dic-2026. (2) `QUIVO_Sis Cont_Especificacion Funcional Backlog Revision Angel.pdf` — CEO, v2.0, 8-dic-2026 |
| Evaluador | Dirección técnica QUIVO, 9-dic-2026 |
| Resultado | Se adopta la **revisión del CEO v2.0 como base** del backlog final, con las correcciones y agregados de este documento. El backlog de la pasante queda sustituido |
| Backlog final | [`docs/backlog.md`](backlog.md) |

---

## 1. Veredicto en una tabla

| Criterio | Pasante | CEO v2.0 | Comentario |
|---|---|---|---|
| Entiende el negocio (hojas, ahorro, cajas) | Parcial | Sí | La pasante capta las reglas; el CEO agrega identidad, origen y trazabilidad |
| Roles y permisos coherentes | **No** (contradicción interna) | Sí | Ver 2.1 |
| Modelo de identidad (socio, vehículo, placa, tercero) | No | Sí | Placa como clave = error clásico |
| CxC / CxP (dolor de la contadora) | Genérico (3 historias) | Detallado (9 historias) | |
| Arqueos y tesorería | Conteo sin ciclo de vida | Apertura, cierre, reapertura, conciliaciones | Falta supervisor (pedido en chat) |
| Motor contable | Una cuenta Debe / una Haber | Multi-línea, condiciones, vigencia | |
| Comprobantes, numeración, impresión | No | Parcial (COM-01/02) | Falta correlativo continuo y monto en letras |
| Bitácora, respaldos, migración | No | Bitácora y respaldo sí; migración solo "IMP-01" | Migración subestimada |
| Criterios de aceptación medibles | No | Sí (T01–T14, simulación ch. 9) | |
| Prioridad, estimación, calendario | No | Secuencia sin calendario | El 28-dic exige corte explícito |
| Centros de costo / fondos | No | No | **Brecha de ambos** |
| Catálogo de conceptos (~104) | No | No (solo 5 operaciones AUX) | **Brecha de ambos** |
| Tributario | No | No | **Brecha de ambos** |
| Moneda extranjera (más allá del TC) | No | Parcial | Diferencia de cambio y reexpresión ausentes |

## 2. Errores del backlog de la pasante

### 2.1 Errores confirmados (deben corregirse)

| # | Error | Evidencia | Corrección |
|---|---|---|---|
| E1 | Sección 1 dice que el contador corrige o elimina el mismo día, pero ADM-01/02 dicen que corregir y anular el mismo día es **exclusivo** del administrador | Backlog §1 vs §3 | CEO (chat 7-dic): "la contadora es quien puede modificar el mismo día, no solo el admin; el admin puede modificar otros días". → ROL-02 (CON mismo día) y ROL-03 (ADM históricos controlados) |
| E2 | La auxiliar **compra inventario** (AUX-01) | Backlog §4 | La auxiliar no compra. Compras → INV-01 (contadora) |
| E3 | La auxiliar **no vende materiales** | Backlog §4: "no registra … ventas de materiales" | Vende panters y letreros, cobra frecuencias y reposiciones → AUX-01..05 |
| E4 | "Eliminar" un asiento el mismo día | Backlog §1 | Nunca se borra: se anula conservando el registro y se excluye su efecto una sola vez |
| E5 | La placa y el nombre funcionan como identificadores | CON-01/02 | ID interno estable + titularidad por vigencia (ID-01/02) |
| E6 | CTB-02 vincula un concepto a **una** cuenta Debe y **una** Haber | Backlog §7 | Una venta de material genera 4 líneas; la hoja con ahorro, 3. Motor multi-línea versionado (CTB-02) |
| E7 | Arqueo sin apertura, cierre, responsable ni supervisor | ARQ-01/02 | ARQ-01..06 + supervisor (chat 30-nov) |
| E8 | "Saldo suficiente para pagos en efectivo" en una **compra** de la auxiliar | AUX-01 | Desaparece con E2; la validación de caja va a egresos (VAL-01) |
| E9 | El alcance "no incorpora otros roles, flujos de aprobación ni auditoría" | Backlog §11 | La cotización incluye usuarios y auditoría (§11–12). Bitácora es obligatoria (AUD-01) |
| E10 | Planillas "pendiente, sin campos" | Backlog §11 | El CEO definió el motor salarial por vigencia (chat 8-dic) → PLA-01..03 |

### 2.2 Omisiones de la pasante

Comprobantes y reimpresión; numeración; ficha económica del socio; kardex anual consultable y exportable; CxC/CxP con aplicación de pagos y antigüedad; conciliación auxiliar ↔ mayor; inventario valorizado y stock mínimo; activos con bajas y transferencias; bitácora; respaldos y restauración; migración del sistema actual; pruebas de aceptación; prioridades y estimaciones.

### 2.3 Aciertos de la pasante (se conservan)

- Validaciones transversales VAL-01..12 (se mantienen como criterios de aceptación).
- Reversión sin borrar, con ejemplo numérico correcto (900 − 900 + 200).
- Semanas sin compra no generan deuda; bloqueo de la nueva gestión con regularización pendiente.
- BCB marcado como pendiente técnico, sin inventar cotizaciones.
- "No bloquear indiscriminadamente todos los saldos negativos contables": criterio profesional correcto.
- Denominaciones de arqueo tomadas del formato fotografiado.

## 3. Evaluación de la revisión del CEO v2.0

**Se adopta como base.** Es una especificación funcional sólida: separa C/A/M/P, conserva IDs, define identidad estable, navegación bidireccional, CxC/CxP con aplicaciones de pago, dos arqueos, motor versionado, catorce pruebas transversales y una prueba de extremo a extremo con cifras.

Brechas y ajustes que agrega la dirección técnica:

| # | Brecha en v2.0 | Fuente | Agregado (ID final) |
|---|---|---|---|
| B1 | Sin **centros de costo / fondos** | Informe SMTT (Pro-Canastón, Pro-Deporte, Pro-Festividad, FAS); "Fondos" del legado | CC-01 dimensión en reglas y asientos; CC-02 informe económico por fondo |
| B2 | La auxiliar opera "cinco operaciones" fijas; el sindicato cobra ~104 conceptos | Catálogo de ingresos; reportes diarios (seguro social, derecho de trabajo, cuota sindical…) | CAT-01 catálogo de conceptos con tarifa por vigencia, regla, fondo y rol habilitado. AUX-01..05 se implementan sobre el catálogo |
| B3 | Correlativos no definidos | Recibos HR 18705, AH 15904, MV 3441, egreso 1711 | NUM-01 series por tipo que continúan la numeración actual; NUM-02 monto en letras |
| B4 | Los **4 reportes diarios** que la contadora usa hoy no están como historias | Carpeta de reportes de la contadora | REP-01..04 (prioridad MVP) |
| B5 | Migración reducida a "validar con referencia 2026" | IMP-01 | MIG-01..05: personas, vehículos, saldos de ahorro por socio, kardex 2026 por vehículo, obligaciones abiertas, correlativos |
| B6 | Moneda extranjera limitada al tipo de cambio | CxP $us 38.000; CxC M/E | FX-01 TC manual con evidencia (MVP); FX-02 diferencia de cambio y reexpresión |
| B7 | Tributario ausente | Pagos a personas sin factura; alquileres | TAX-00 (decisión de la contadora) |
| B8 | Supervisor del arqueo | Chat 30-nov: "quién hace el arqueo (supervisor) a quién" ; foto del arqueo real | Campo supervisor en ARQ-01/02 |
| B9 | Tres planes de cuentas (pruebas, oficial, externos) | Chat 2-dic | CTB-01 admite versiones de plan; "externos" queda como decisión |
| B10 | Flujo mensual, no semanal | Chat 30-nov | Reportes y flujo con periodo mensual por defecto |
| B11 | Sin calendario (la cotización estimó 4–6 semanas) frente a uso el 28-dic | Chat 8-dic | Corte MVP explícito y regla de corte (backlog §2) |
| B12 | Multi-organización no contemplado | Chat 8-dic: "solo con este sindicato, no sabemos con otros" | DEV-02: aislamiento por organización desde el esquema inicial |
| B13 | DoD sin componente técnico | — | DoD: prueba de BD, permiso negativo en servidor, efecto contable verificado, bitácora, CI verde |

Ajustes menores:

- **SOC-01 (ficha 360)** pasa a enero: en el MVP basta la consulta de kardex y ahorro por socio; la ficha completa necesita CxC/CxP maduras.
- **EXT-01..04 (BCB)**: el spike corre en paralelo, pero el MVP usa tipo de cambio manual con evidencia. No se bloquea el go-live por un servicio externo no probado.
- **DASH-01** y **BEN-01** quedan como mejora (M) en la fase 3, como propone el propio CEO.

## 3b. Ajustes tras la crítica adversarial (9-dic)

Una revisión independiente (contador + arquitecto, contexto limpio) encontró 25 problemas en la primera versión del backlog y la arquitectura de la dirección técnica. Se aplicaron 24; el detalle técnico está en [`arquitectura.md`](arquitectura.md) §9. Los de impacto funcional:

| Hallazgo | Cambio |
|---|---|
| Hoja + ahorro en una operación descuadra los arqueos (dos cajas físicas, dos series) | Una operación = una caja + una moneda + una serie; la ventanilla crea HR y AH juntas en una transacción |
| Imposible aprobar el 22-dic un balance de apertura de una gestión no cerrada | Dos cortes: operativo 28-dic, contable 1-ene con saldos provisionales y ajuste posterior |
| La corrida en paralelo implicaba doble digitación | Asiento resumen diario (REP-05) al sistema actual; comparación de saldos |
| El corte operativo dependía de datos migrados en M3 | Migración operativa (afiliados, ahorro, kardex, stock, correlativos) pasa a M2 contra una cuenta transitoria |
| Asientos inmutables sobre el plan de pruebas | Plan del go-live = exportación del plan vigente de Contabilidad Visual (DEC-01) |
| Kardex por vehículo puede ser la clave equivocada | DEC-05 decide vehículo o puesto/afiliación antes del esquema |
| Dependencias de CxC en M1 | KAR-03 a M3; AUX-03 sin CxC en el MVP |
| VAL-08 bloquearía en enero a todo vehículo con menos de 48 hojas | Bandera con periodo de gracia (DEC-04) |
| Tributario decidido después de registrar | TAX-00 adelantado al 13-dic con alcance "replicar lo actual"; líneas de impuesto en el motor |
| Sin contingencia ante caídas | CNT-01 talonario preimpreso + registro posterior |
| Capacitación recién en febrero | CAP-01 en el MVP |
| Capacidad irreal | QA-02, ROL-03, APO-01 y CTB-04 salen del MVP |
| Préstamos $us ya vencidos | DEC-17 confirma estado; capital e intereses separados |

No aplicado: el recorte de CXP-02 (pagos a proveedores). Sin pagos, una CxP registrada no sirve desde el 1-ene, y la contadora señaló CxP como su principal problema.

## 4. Destino de cada historia de la pasante

| ID pasante | Destino | ID final |
|---|---|---|
| ADM-01 Corregir mismo día | Sustituida (rol CON, no exclusivo ADM) | ROL-02 |
| ADM-02 Anular mismo día | Sustituida | ROL-02 |
| ADM-03 Revertir días anteriores | Mantenida y ampliada (reapertura controlada) | ROL-03 |
| ADM-04 Historial de correcciones | Sustituida por bitácora general | AUD-01 |
| AUX-01 Compra de inventario | **Eliminada para AUX**; trasladada a contadora | INV-01 |
| AUX-02 Venta de hoja de ruta | Sustituida | AUX-01 |
| CON-01 Socios | Sustituida (identidad estable) | ID-01 |
| CON-02 Vehículos | Sustituida (titularidad por vigencia) | ID-02 |
| CON-03 Venta de hojas | Fusionada | AUX-01 |
| CON-04 Regularizar hojas | Ampliada | KAR-02, KAR-03 |
| CON-05 Registrar ahorros | Ampliada | AHO-01 |
| CON-06 Registrar aportes | Ampliada | APO-01 |
| CON-07 Devolver ahorros | Ampliada | AHO-03 |
| CON-08 Otros ingresos | Sustituida por catálogo | CAT-01, OPE-01 |
| CON-09 Egresos | Mantenida | OPE-02 |
| CON-10 Materiales | Ampliada | INV-01 |
| CON-11 Compras | Mantenida (rol CON) | INV-01 |
| CON-12 Venta de materiales | Ampliada (también AUX) | AUX-04, AUX-05 |
| CON-13 Transferencias | Mantenida | BAN-01 |
| ARQ-01 / ARQ-02 | Ampliadas (ciclo de vida, supervisor, 2 monedas) | ARQ-01..05 |
| BAN-01 Conciliación | Ampliada | BAN-02..05 |
| CTB-01 Cuentas | Ampliada | CTB-01 |
| CTB-02 Concepto → cuenta | **Rehecha** (multi-línea, versionada) | CTB-02 |
| CTB-03 Saldos iniciales | Ampliada (plantilla Excel + auxiliares) | CTB-03 |
| CTB-04/05/06 Diario, Mayor, Comprobación | Mantenidas | CTB-06 |
| CTB-07 Cerrar gestión | Ampliada (apertura siguiente) | CTB-05 |
| ACT-01/02 Activos y depreciación | Ampliadas | ACT-01..03 |
| ACT-03/04/05 CxC, CxP, pagos | **Rehechas** | CXC-01..05, CXP-01..04 |
| EF-01..08 | Mantenidas + criterios de reconciliación | EF-01..08 |
| BCB-01 | Ampliada (spike, UFV, contingencia) | EXT-01..04, FX-01 |
| VAL-01..12 | Conservadas como criterios de aceptación y pruebas | QA-01 |

## 5. Recomendaciones al equipo

1. El documento del CEO prevalece sobre los ejemplos didácticos; el plan de cuentas oficial y los saldos de apertura de la contadora prevalecen sobre ambos.
2. Ninguna regla marcada "P" se programa con valores inventados: se parametriza y se bloquea su activación hasta la aprobación.
3. Toda historia del MVP se acepta solo con evidencia: prueba automatizada en servidor + recibo/reporte impreso revisado por el CEO.
