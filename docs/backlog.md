# Backlog final — Sistema Contable SMTT

| | |
|---|---|
| Versión | 1.5 — 21-dic-2026 (requerimientos de Anett) |
| Base | Revisión del CEO v2.0 (8-dic) + correcciones de [`evaluacion-backlog.md`](evaluacion-backlog.md) + «Respuestas definitivas para la base de datos» v2.0 del CEO (10-dic) |
| Fuente única para Linear | Equipo `SIS` — cada fila = un issue. El ID va al inicio del título: `[AUX-01] …` |
| Convenciones | **Tipo** (del CEO): C corrección · A alcance · M mejora · P pendiente de decisión. **Prioridad** Linear: 1 urgente · 2 alta · 3 media · 4 baja. **Est.**: puntos (1, 2, 3, 5, 8). **Rol**: ADM, CON, AUX, DEV. |

## 0. Definition of Done (todas las historias)

1. Criterio de aceptación demostrado con **prueba automatizada en servidor** (pgTAP o integración) y, si tiene UI, revisado en pantalla.
2. **Permiso negativo probado**: un rol no autorizado recibe error del servidor, no solo un botón oculto.
3. Efecto contable verificado: asiento balanceado, auxiliar = cuenta de control.
4. Evento en bitácora cuando la acción modifica datos.
5. Exportación/impresión cuando aplique.
6. CI verde (typecheck, lint, pruebas, build). Revisión según reglas del repo.
7. Reglas marcadas P: parametrizadas y **bloqueadas** hasta aprobación; nunca valores inventados.

**Registro de cambios**

- **1.7 (25-dic-2026)**: REP-10, REP-11, REP-12, EF-34 e INV-04, por las correcciones del CEO del 23-dic ([`fuentes/respuestas-ceo-2026-12-23-grupo.md`](fuentes/respuestas-ceo-2026-12-23-grupo.md)). Sin puntos: son pedidos posteriores al 21-dic y no cambian el avance.
- **1.8 (25-dic-2026)**: RSK-01 a RSK-08, reskin con la línea gráfica de QUIVO, pedido por el CTO. El detalle está en Linear (proyecto P5). Sin puntos: no cambian el avance.
- **1.6 (22-dic-2026)**: CTB-09 (ajustes y cierre de gestión), EF-32 (emisión de los estados financieros) y la consulta DEC-35, pedidas por el CEO el 21-dic ([`plan-cierre-gestion.md`](plan-cierre-gestion.md)). Suman 8 puntos.
- **1.5 (21-dic-2026)**: quince historias y decisiones nuevas (de DEC-27 a QA-06), casi todas de los requerimientos de Anett, con su estado contra lo construido en [`fuentes/requerimientos-anett-2026-12-21.md`](fuentes/requerimientos-anett-2026-12-21.md). No suman puntos a P1 hasta que se aprueben. Cambia DEC-03: la auxiliar puede registrar ahorro sin hoja (CEO, 21-dic).
- **1.4 (18-dic-2026)**: el CEO entregó su plan de cuentas V1.0; se adopta con correcciones ([`plan-cuentas-modelo/cambios.md`](plan-cuentas-modelo/cambios.md)). Issues nuevos, asignados a Anett: DEC-24, DEC-25, DEC-26, CAT-02 y QA-05. CC-01 suma el reparto de un cobro entre varios fondos y FX-02, las cuentas separadas de ganancia y pérdida.
- **1.3 (15-dic-2026)**: decisión firme del CTO: el sistema se entrega en 0 km, vacío. No se migra ni se carga ningún dato real del sindicato ni del sistema actual. Todo lo que decía cargar, migrar, importar o reproducir datos reales se reorienta a datos ficticios (DEMO-01) para probar cada funcionalidad. Los datos reales los carga el sindicato al final, con las pantallas de CFG-01. Se cancela REP-05 (sin corrida en paralelo). Cambian: QA-03, CTB-03, ARQ-03, CTB-01, CTB-07, NUM-01, CAT-01, KAR-02, KAR-03, AHO-03, BAN-02, IMP-01, IMP-02, CAP-01, DEMO-01, CFG-01, DEC-01, DEC-02, DEC-03, DEC-17. Los totales por milestone no se recalcularon.
- **1.2 (10-dic-2026)**: respuestas del CEO a las decisiones P4.

## 1. Proyectos y milestones

> **21-dic-2026 (CTO):** nada queda para enero ni febrero; P2 y P3 pasan al 28-dic. Orden y riesgo en [`plan-28-dic.md`](plan-28-dic.md).

| Proyecto | Milestone | Fechas | Objetivo |
|---|---|---|---|
| **P1 · MVP Go-Live 28-dic** | M0 Fundaciones | 9–12 dic | Esquema con aislamiento por org, roles, motor contable, bitácora, pruebas base |
| | M1 Recaudación | 12–18 dic | Ventanilla completa con recibos; **demo al CEO 18-dic** (inicio de UAT incremental) |
| | M2 Caja, cierre diario y operativo mínimo | 18–27 dic | Egresos, 4 arqueos, corrección mismo día, 4 reportes diarios, configuración inicial (CFG-01), contingencia, capacitación. **Go-live operativo 28-dic** |
| | M3 Contabilidad núcleo y UAT | 21 dic–3 ene | Asiento de apertura (función), libros, CxC/CxP núcleo, regularización |
| **P2 · Obligaciones, Tesorería e Inventario** | F2-A Cartera y ahorros | hasta 28 dic | CxC/CxP completas, ficha 360, devolución de ahorros, aportes, reversión histórica |
| | F2-B Tesorería y conciliaciones | hasta 28 dic | Conciliación bancaria y de auxiliares, ajustes |
| | F2-C Inventario y moneda extranjera | hasta 28 dic | Kardex valorizado, BCB, diferencia de cambio |
| **P3 · Planillas, EEFF y Cierre** | F3-A Planillas | hasta 28 dic | Motor salarial por vigencia |
| | F3-B Activos y estados financieros | hasta 28 dic | Activos, 5 EEFF, informe por fondo, indicadores |
| | F3-C Cierre de gestión y entrega | hasta 28 dic | Cierre/apertura, seguridad, capacitación, acta |
| **P4 · Decisiones de negocio** | D1 Antes de M1 | hasta 13–16 dic | Insumos para ventanilla y esquema |
| | D2 Antes de M3 | hasta 20 dic | Reglas para contabilidad |
| | D3 Antes de fases 2–3 | hasta 15 ene | Planillas, archivo |

**Sistema nuevo, sin migración** (CTO, 10-dic; reemplaza todo lo de abajo sobre plan v0, `.bak`, MIG-*, saldos migrados, CTB-07 y apertura con saldos del sistema actual):

- No se cargan cuentas ni saldos del sistema actual, ni se espera el `.bak`. Contabilidad Visual y los documentos del cliente son referencia para entender cómo opera el sindicato y hacerlo mejor.
- **Excepción: los formatos de impresión** de la contadora (hoja de ruta, recibo de ahorro, venta de materiales) se siguen usando tal cual (COM-01).
- **Plan de cuentas**: diseño propio de QUIVO para un sindicato de transporte. Se entrega como **plan modelo** que la contadora importa y ajusta en CFG-01; no viene precargado.
- Lo que el sindicato tenga al empezar (efectivo en cajas, número de recibo siguiente y, si quiere, otros saldos) lo registra él mismo desde la pantalla: CFG-01 y un asiento de apertura manual (CTB-03), que es función del sistema, no migración.
- Quedan descartadas MIG-01..06, MIG-H0, la historia 2022–2026 (§P5) y CTB-07 como traspaso v0→v1. El cambio entre versiones del plan sigue existiendo para el futuro.

**Regla de datos (CTO, 15-dic, firme)**: el sistema se entrega en 0 km. El equipo no carga, migra ni reproduce ningún dato real; todas las pruebas, demos, UAT y capacitaciones usan datos ficticios de DEMO-01 (nombres y placas inventados, nunca datos reales de socios). Las decisiones DEC-* piden solo reglas y formatos, no valores reales para cargar. Cargar la caja inicial, los socios, las tarifas y los saldos es operación del sindicato, con CFG-01, al recibir el sistema y fuera de nuestro alcance. Lo que sigue en este párrafo y en los de arriba que hable de cargar datos reales queda reemplazado por esta regla.

**Respuestas de la contadora (10-dic)** a las 5 preguntas que faltaban en su guía (registro histórico: las consecuencias sobre plan v0, `.bak` y MIG-* quedaron sin efecto por la entrega 0 km). Correspondencia confirmada por el CTO:

| # | Pregunta | Respuesta | Consecuencia |
|---|---|---|---|
| 1 | ¿Acepta que la ventanilla arranque el 28-dic mientras ella cierra 2026 en el sistema actual, con un resumen diario? | No | Se cae la corrida en paralelo |
| 2 | ¿Puede exportar el catálogo completo de cuentas? | No | El plan v0 hay que sacarlo de la base del sistema actual |
| 3 | ¿Último número de cada serie de recibos a la fecha de corte? | Depende | Se toma el mismo día del corte (MIG-05) |
| 4 | ¿Quién tiene la base `kallpalla2025` y puede dar un respaldo `.bak`? | La contadora; consultar en persona | El `.bak` es la fuente de catálogo, saldos, socios y series: MIG-H0 pasa a ser el primer paso de la migración |
| 5 | ¿Puede entregar los saldos de ahorro por socio al 27-dic? | No | Se sacan del `.bak` |

**Decisión (CTO, 10-dic)**: se mantiene el **28-dic, corte directo**: desde ese día todo se registra en el sistema nuevo, sin corrida en paralelo. Se evaluó y descartó el 1-feb-2027. Reemplaza lo que arriba diga de corrida en paralelo. Condiciones para llegar:

- **Entrega 0 km** (CTO, 10-dic): el sistema se entrega listo para usar y sin ningún dato precargado. El sindicato lo configura desde la pantalla (CFG-01) y se prueba con datos ficticios (DEMO-01). Las historias MIG-* están canceladas. Lo que eso exige al sistema:
  - Ventanilla da de alta socio y vehículo en el momento (sin duplicar por placa y documento).
  - El número inicial de cada serie y el saldo de las 4 cajas los escribe el sindicato en CFG-01 antes del primer recibo. La serie no se puede cambiar una vez usada.
  - Kardex y ahorros muestran solo lo registrado desde la puesta en marcha: la pantalla debe decirlo.
  - Sin plan de cuentas cargado, las operaciones quedan registradas y pendientes de contabilizar (regla de corte de abajo).
- **Por resolver con la contadora**: los días 28 al 31-dic quedan en el sistema nuevo, pero ella cierra 2026 en el actual. REP-05 (resumen para el sistema actual) se canceló el 15-dic: sin corrida en paralelo no hace falta; si ella pide un resumen de esos días, se usa REP-02/REP-04.

**Regla de corte**: si al **20-dic** la contadora no aprobó las cuentas del plan modelo que usa la ventanilla, el 28-dic arranca solo con registro operativo y los asientos se generan al validarse (las operaciones quedan con ID único, pendientes de contabilizar una sola vez). El corte operativo no se mueve por el plan de cuentas.

**Capacidad**: ver totales al pie de cada milestone. Ya se recortó del MVP: QA-02, ROL-03, APO-01 (a F2-A) y CTB-04 (a F2-B). Si M1 se atrasa, el siguiente recorte es AUX-02 (si DEC-03 no llega el 13-dic) y QA-03. Nunca se recorta M0. El 24 y 25-dic no se cuentan como días hábiles.

---

## P1 · MVP Go-Live 28-dic

### M0 Fundaciones (9–12 dic)

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| DEV-01 | Repositorio, CI y entornos (Next.js + Supabase local, que hace de staging) | A | Plataforma | DEV | 1 | 3 | — | `supabase start` + `next dev` levantan; CI corre typecheck, lint, pgTAP y build en cada PR; branch protection activa |
| DEV-02 | Esquema núcleo multi-organización con aislamiento garantizado en la base | A | Plataforma | DEV | 1 | 5 | DEV-01 | Todas las tablas con `org_id` y FK compuestas `(org_id, id)`; vistas `security_invoker`; funciones `SECURITY DEFINER` con `search_path=''`, org derivada de `auth.uid()` (nunca del payload) y `EXECUTE` revocado a `public/anon`; pgTAP: usuario de la org A con IDs de la org B recibe error en cada función y vista; advisor de seguridad de Supabase en CI |
| ROL-01 | Roles ADM/CON/AUX con cuentas personales y permisos en servidor | C | Seguridad | ADM | 1 | 3 | DEV-02 | Solo 3 roles (DEC-10). AUX: solo hoja, frecuencias, reposición, panters, letreros, emitir y reimprimir (DEC-03); el servidor rechaza todo lo demás (T01); sin usuarios compartidos |
| AUD-01 | Bitácora append-only y consulta con filtros | A | Seguridad | ADM/CON | 1 | 3 | DEV-02 | Cada cambio registra actor, rol, acción, antes/después, motivo, timestamp; nadie (ni ADM) puede editar o borrar la bitácora; filtros por módulo, usuario y fecha |
| PER-01 | Periodos y gestiones con estado abierto / en revisión / cerrado | A | Contabilidad | CON | 1 | 2 | DEV-02 | Registro en periodo cerrado rechazado en servidor (VAL-11, T03) |
| CTB-01 | Plan de cuentas jerárquico: un plan oficial activo con versiones e importación Excel | A | Contabilidad | CON | 1 | 3 | DEV-02 | Código único y jerárquico (VAL-12); solo cuentas imputables reciben líneas; cuenta con movimientos no se elimina, se inactiva; importación Excel prevalida duplicados y jerarquía antes de aplicar (se prueba con un archivo ficticio); crear desde cero o agregar subcuentas; un solo plan activo (DEC-01, DEC-12); el plan modelo de QUIVO se entrega como archivo importable en CFG-01, no precargado ni cargado desde el sistema actual |
| CC-01 | Fondo/proyecto como dimensión analítica en reglas y líneas de asiento | A | Contabilidad | CON | 2 | 2 | CTB-01 | DEC-13 opción B: sin caja ni balance por fondo. Catálogo abierto con vigencia (no solo los 5 del informe); cada concepto define su fondo por defecto, o un reparto de importes fijos entre varios fondos que suma el total (DEC-25; falta en el motor); desactivar un fondo no reclasifica historia |
| CTB-02 | Motor de reglas contables multi-línea, condicional y versionado | C | Contabilidad | CON | 1 | 8 | CTB-01, CC-01 | Regla dura: una operación = una caja + una moneda + una serie. Venta de material: 4 líneas (Caja/Ingreso/Costo/Inventario). Hoja: Caja ingresos 90 / Ingreso 90; ahorro en operación aparte: Caja ahorro 10 / Ahorro del afiliado 10. Condiciones por moneda y medio de pago; líneas de retención capturadas a mano por la contadora con respaldo, sin cálculo automático (TAX-00); cuenta en USD exige importe ME y TC; residuo de redondeo a la línea mayor que no sea de caja; cada asiento mueve la caja exactamente como la operación; cambiar una regla no altera asientos anteriores; Debe=Haber obligatorio (VAL-05) |
| NUM-01 | Series y correlativos sin saltos, con número inicial configurable | A | Comprobantes | DEV | 1 | 2 | DEV-02 | Series HR, AH, MV, EG, IN, TR configurables con número inicial (lo escribe el sindicato en CFG-01); 50 registros concurrentes no producen saltos ni duplicados |
| QA-01 | Suite de pruebas de BD: VAL-01..12 y base de T01–T14 | A | Calidad | DEV | 1 | 5 | CTB-02 | Cada validación transversal tiene una prueba pgTAP en CI |

_Total: 10 historias, 36 puntos._

### M1 Recaudación (12–18 dic)

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| UI-01 | Shell de la aplicación: login, navegación por rol, pantalla de ventanilla | A | UI | DEV | 1 | 3 | ROL-01 | Cada rol ve solo su menú; la auxiliar entra directo a `/register` |
| ID-01 | Personas y socios: alta, búsqueda principal por placa y alternativa por nombre, CI o código (DEC-19) | A | Socios | CON | 1 | 3 | DEV-02 | Homónimos y socios con varios vehículos se muestran diferenciados; una persona puede ser socio y proveedor sin duplicarse |
| ID-02 | Vehículos, historial de placas y titularidad por vigencia | A | Socios | CON | 1 | 3 | ID-01 | Cambio de placa o de titular no rompe relaciones ni reasigna deudas históricas (T12) |
| CAT-01 | Catálogo de conceptos con naturaleza, tarifas por vigencia, fondo y rol habilitado | A | Catálogos | CON | 1 | 5 | CTB-02, CC-01 | La contadora crea y clasifica cada concepto (DEC-16: ingreso libre, restringido, pasivo de tercero, garantía, aporte, cobro de CxC); concepto sin regla aprobada no se usa. Los conceptos de prueba son ficticios (DEMO-01); los reales los carga el sindicato en CFG-01; ningún precio en código (frecuencia 54 = referencia sin confirmar); nueva tarifa futura no cambia ventas pasadas |
| INV-01 | Productos (panters, letreros) y compras al contado o a crédito, con promedio ponderado móvil | C | Inventario | CON | 1 | 3 | CAT-01 | Compra aumenta stock y caja/CxP una sola vez y recalcula el costo promedio (10 a Bs 20 + 10 a Bs 26 = Bs 23; vender 1 deja 19 por Bs 437); AUX no puede comprar (T01). Método pendiente de confirmar por la contadora (DEC-07) |
| AUX-01 | Cobro en ventanilla: hoja de ruta (y ahorro en la misma acción) | C | Recaudación | AUX | 1 | 5 | CAT-01, ID-02, NUM-01 | Una sola acción crea, en una transacción, una operación HR (caja ingresos) y otra AH (caja ahorro) si hay ahorro; precio vigente automático; **solo efectivo** (DEC-18); actualiza kardex del vehículo, caja y asiento; bloquea semana duplicada (VAL-07); **no** bloquea por hojas faltantes de la gestión anterior (DEC-04, VAL-08 eliminada); doble clic = un solo recibo (T04); el grupo bloquea todas sus cajas antes de la primera operación (`plan-motor-contable.md`). Ahorro en la misma acción sujeto a la respuesta 06 de la contadora |
| AUX-02 | Cobrar frecuencias (radio móvil, camionetas, volquetas) | C | Recaudación | AUX | 2 | 2 | CAT-01 | Tarifa configurada; sin doble cobro del mismo periodo y vehículo |
| AUX-03 | Cobrar reposición de material | C | Recaudación | AUX | 2 | 2 | CAT-01 | MVP: cobro con ingreso y salida de stock si hay entrega. La aplicación a una CxC de origen se agrega en F2-A (CXC-05) |
| AUX-04/05 | Vender panters y letreros | C | Recaudación | AUX | 1 | 3 | INV-01 | Precio automático; stock suficiente (VAL-03); dos ventas simultáneas de la última unidad: una se rechaza (T05); registra costo de venta |
| AHO-01 | Registrar ahorro voluntario con recibo AH independiente | A | Ahorros | CON | 1 | 3 | CAT-01 | Importe variable; aumenta caja de ahorro y pasivo del afiliado; nunca ingreso ni interés; AUX no lo registra por separado (DEC-03, DEC-14) |
| AUX-06 | Emitir y reimprimir recibos | A | Comprobantes | AUX | 1 | 2 | NUM-01 | Reimpresión marcada como copia; no crea cobro ni asiento |
| COM-01 | Formatos imprimibles de recibos y comprobantes (ingreso, egreso, traspaso) | A | Comprobantes | CON | 1 | 3 | AUX-06 | **Hoja de ruta, recibo de ahorro y venta de materiales siguen los formatos de la contadora** (CTO, 10-dic): mismos campos, orden y textos (línea, placa, semana, código, descripción, cantidad, precio, importe, monto en letras, firmas, hora). Egreso, ingreso y traspaso con el mismo estilo. Muestra usuario y origen; reimpresión marcada como copia |
| NUM-02 | Monto en letras en recibos | A | Comprobantes | DEV | 2 | 1 | COM-01 | "DOSCIENTOS NOVENTA Y NUEVE 00/100 Bs" correcto para 0,10 a 999.999,99 (prueba unitaria) |
| KAR-01 | Consultar kardex de hojas por vehículo (placa), socio y gestión | A | Kardex | CON | 2 | 3 | AUX-01 | Kardex independiente por vehículo; dos vehículos del mismo socio no se suman; lista de semanas, recibo, estado, usuario y precio histórico; lista informativa de semanas sin comprar de todos los vehículos, con filtro por línea y modalidad |
| DEMO-01 | Datos ficticios para probar el sistema completo | A | Calidad | DEV | 1 | 2 | CTB-02, CAT-01, ID-02 | Un comando deja la base local con usuarios de los 3 roles, plan, conceptos, tarifas, socios, vehículos y operaciones, creados con las mismas RPC del sistema; un escenario documentado por funcionalidad, con resultado esperado calculado a mano; nombres y placas inventados, ningún dato real; nunca en producción y un comando para dejar la base vacía; crece con cada módulo. Es el lugar central de los datos de prueba de QA, UAT y capacitación |

_Total: 15 historias, 43 puntos._

### M2 Caja, cierre diario y operativo mínimo (18–27 dic)

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| OPE-01 | Otros ingresos de la contadora sobre el catálogo | A | Recaudación | CON | 2 | 2 | CAT-01 | Cualquier concepto habilitado para CON (afiliaciones, alquileres, garantías) genera recibo y asiento según su regla |
| OPE-02 | Registrar egresos con beneficiario, concepto, fondo y respaldo | A | Tesorería | CON | 1 | 3 | CTB-02 | Recibo de egreso correlativo; `FOR UPDATE` sobre la caja: dos egresos simultáneos no superan el saldo (VAL-01, T06); retención aplicada si la regla del concepto la activa (TAX-00): sale el neto; alerta de posible duplicado (mismo beneficiario, concepto y día) |
| BAN-01 | Cuentas bancarias y transferencias caja ↔ banco | A | Tesorería | CON | 2 | 3 | CTB-02 | Depósito no es ingreso ni gasto; conserva referencia |
| FX-01 | Tipo de cambio manual con evidencia y TC histórico por operación | A | Moneda | CON | 2 | 2 | CTB-02 | Operación en USD exige la tasa contable BCB del día (DEC-08); guarda aparte la tasa real si difiere; avisa si el cambio implícito se aleja mucho de la tasa contable; nada se recalcula después |
| ARQ-03 | Apertura de jornada de caja y saldos iniciales de las 4 cajas | A | Arqueos | CON | 1 | 2 | OPE-02 | Saldo inicial = cierre anterior o apertura autorizada (primer día: el saldo contado que escribe el sindicato en CFG-01, con evidencia; las pruebas usan saldos ficticios); fecha contable de caja = jornada abierta, no editable; registro con contingencia (CNT-01) permitido solo por CON |
| ARQ-01/02 | Arqueos de caja de ingresos y de ahorro, por moneda, con responsable y supervisión opcional | A | Arqueos | CON | 1 | 5 | ARQ-03 | 4 conteos independientes (ingresos Bs/USD, ahorro Bs/USD); denominaciones configurables, iniciales Bs 200..0,10 y USD 100/50 (DEC-06); la contadora cuenta y firma, el ADM puede supervisar (DEC-10); esperado = apertura + entradas − salidas; no compensa entre monedas ni cajas; banco y cheques aparte |
| ARQ-04 | Movimientos de caja por usuario y medio de pago | A | Arqueos | CON | 2 | 2 | ARQ-03 | Total AUX + CON + ADM = efectivo registrado de la caja |
| ARQ-05 | Diferencias, recuento, cierre y exportación del arqueo | A | Arqueos | CON | 1 | 3 | ARQ-01/02 | Faltante de Bs 20 visible sin ajuste automático (T10); recuento conserva conteos previos; ajuste solo justificado |
| ROL-02 | Corrección y anulación del mismo día por la contadora | C | Correcciones | CON | 1 | 5 | AUD-01 | "Mismo día" según fecha real en La Paz; motivo obligatorio; recalcula kardex, caja, stock y asiento; conserva creador AUX y editora CON (T02) |
| REP-01 | Reporte general de ingresos (detalle por documento y serie) | A | Reportes | CON | 1 | 3 | AUX-01 | Mismo layout que el reporte actual: fecha, número, cliente, código, cantidad, Bs, $us; agrupado por serie HR, MV, AH |
| REP-02 | Resumen de ingresos por concepto | A | Reportes | CON | 1 | 2 | REP-01 | Agrupa por grupo (servicios, materiales) y concepto con cantidades e importes |
| REP-03 | Reporte de caja de ahorro | A | Reportes | CON | 1 | 2 | AHO-01 | Ingresos y egresos de la caja de ahorro con recibo y afiliado; total neto |
| REP-04 | Reporte general de ingresos y egresos (caja diaria) | A | Reportes | CON | 1 | 3 | OPE-02 | Ingresos Bs y $us, egresos efectivo y banco, saldo efectivo; periodo diario o mensual; exporta Excel y PDF |
| MIG-01 | **CANCELADA (sistema nuevo, sin migración).** Migrar personas y vehículos del sistema actual | A | Migración | DEV/CON | 1 | 3 | ID-02 | Plantilla Excel validada por fila; conteo y muestra cotejados con el origen; reporte de control firmado por la contadora |
| MIG-02 | **CANCELADA (sistema nuevo, sin migración).** Migrar saldos de ahorro por afiliado | A | Migración | DEV/CON | 1 | 2 | MIG-01 | Carga contra cuenta transitoria "apertura pendiente" (no depende de DEC-01/02); suma de auxiliares = saldo informado por la contadora; se reclasifica en CTB-03 |
| MIG-03 | **CANCELADA (sistema nuevo, sin migración).** Migrar kardex 2026 por vehículo | A | Migración | DEV/CON | 1 | 3 | MIG-01 | Hojas por vehículo y semana coinciden con el reporte del sistema actual |
| MIG-05 | **CANCELADA (sistema nuevo, sin migración).** Correlativos iniciales y verificación final de carga | A | Migración | DEV | 1 | 1 | NUM-01 | Cada serie continúa en el número siguiente al último del sistema actual |
| DEV-03 | Despliegue a producción, dominio y monitoreo de errores | A | Plataforma | DEV | 1 | 2 | DEV-01 | Producción separada del staging local; errores visibles para el equipo |
| SEG-03 | Respaldo externo y restauración probada | A | Seguridad | DEV | 1 | 3 | DEV-03 | `pg_dump` diario cifrado fuera del servidor de producción (único respaldo: no hay backups gestionados) con retención ≥ 5 años (DEC-11); restauración en entorno limpio recupera asientos, socios, kardex y auxiliares con sus relaciones; procedimiento documentado (T14) |
| MIG-06 | **CANCELADA (sistema nuevo, sin migración).** Migrar stock inicial por producto (cantidad y costo) | A | Migración | DEV/CON | 1 | 1 | INV-01 | Sin stock no se vende (VAL-03); costo inicial = base del promedio móvil; contra cuenta transitoria hasta CTB-03 |
| CNT-01 | Contingencia: talonario preimpreso y registro posterior | A | Recaudación | CON | 1 | 2 | AUX-01 | Serie propia de contingencia; la contadora registra recibos con su fecha original y marca "contingencia"; queda en bitácora |
| CAP-01 | Capacitación de ventanilla y arqueo antes del go-live | A | Entrega | DEV | 1 | 2 | ARQ-05, DEMO-01 | Auxiliar y contadora operan un día simulado completo (cobro, egreso, corrección, arqueo, reportes) sin asistencia, con datos ficticios de DEMO-01; el sistema que se entrega queda vacío |
| CFG-01 | Configuración inicial del sistema vacío | A | Plataforma | ADM/CON | 1 | 3 | UI-01, CAT-01, ARQ-03 | Lista guiada de lo que falta (gestión, series, plan, fondos, conceptos, cajas, usuarios); el número inicial de serie se confirma antes de usarse; una base recién creada llega a su primer recibo solo desde la interfaz; los datos reales (caja inicial, socios, tarifas, saldos) los carga el sindicato al recibir el sistema, fuera de nuestro alcance; plantillas Excel de ejemplo con filas ficticias |
| CAT-02 | Ficha de cada concepto de cobro y pago con su cuenta contable | A | Catálogos | CON | 2 | 2 | CAT-01, DEC-01 | `mapa_conceptos.csv` con serie, quién cobra, fondo, precio estable, importe libre y persona en cada fila; sin precios reales; toda cuenta existe en el plan modelo; insumo de CFG-01b |

_Total: 24 historias, 61 puntos._

### M3 Contabilidad núcleo y UAT (21 dic–3 ene)

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| CTB-03 | Asiento de apertura contable de la gestión con carga de saldos y revisión por fila | A | Contabilidad | CON | 1 | 5 | CTB-01, DEC-01, DEC-02 | Carga desde Excel con revisión por fila, probada con un archivo ficticio; fecha de apertura configurable; el sindicato carga sus saldos conciliados con esta función (DEC-02 define solo formato y reglas; provisional solo con su autorización, seguida de ajuste de cuentas y auxiliares); caja y bancos por moneda, ahorro por socio, CxC/CxP por obligación, inventario valorizado; auxiliares = mayor |
| CTB-06 | Libro Diario, Libro Mayor y Balance de Sumas y Saldos | A | Contabilidad | CON | 1 | 5 | CTB-02 | Salen de los mismos asientos; filtros por fecha, cuenta y fondo; exportan PDF y Excel; sumas Debe = Haber |
| CXC-01 | Crear o reconocer cuentas por cobrar con identidad y origen | A | CxC | CON | 1 | 3 | ID-02, CTB-02 | ID único (CXC-001); deudor socio o tercero; vehículo si aplica; no duplica por el mismo hecho; deuda en Bs o USD, con una o varias cuotas y su vencimiento; sirve también para dinero entregado con cargo a rendir |
| CXC-02 | Aplicar cobros parciales o totales a una obligación | A | CxC | CON | 1 | 3 | CXC-01 | 270 − 90 = 180 (T08); cobro de deuda reconocida no aumenta ingreso; bloquea cobro mayor al saldo (VAL-04); deuda en USD cobrable en Bs a la tasa acordada, con la diferencia registrada aparte (DEC-08); el cobro va a la cuota más antigua |
| CXP-01 | Registrar acreedor y cuenta por pagar (manual o desde compra) | A | CxP | CON | 1 | 3 | ID-01, CTB-02 | Compra a crédito de Bs 3.000 aumenta inventario o gasto y CxP una sola vez; admite USD |
| CXP-02 | Registrar pagos parciales o totales a proveedores | A | CxP | CON | 2 | 3 | CXP-01 | Pagos de 1.000 y 500 sobre 3.000 dejan 1.500 (T09); no vuelve a reconocer gasto |
| KAR-02 | Cierre de kardex y elegibilidad del Canastón por vehículo | A | Kardex | CON | 1 | 3 | KAR-03, DEMO-01 | Mínimo, precio y fecha límite salen de `parametro_gestion` (DEC-05, DEC-22); 45 de 48 = no elegible con faltante 3 (Bs 270); ejecutar dos veces no duplica (T07); no crea CxC salvo que la contadora lo apruebe (pregunta 03); alta a mitad de gestión con mínimo individual autorizado; se prueba con vehículos y hojas ficticios, sin cargar kardex del sistema actual |
| MIG-04 | **CANCELADA (sistema nuevo, sin migración).** Migrar obligaciones abiertas (CxC, CxP y préstamos en $us) | A | Migración | DEV/CON | 2 | 2 | CXC-01, CXP-01, DEC-17 | Préstamos con capital e intereses separados; total por persona y moneda = saldo de control |
| QA-03 | Reproducir un día completo de operación con datos ficticios | A | Calidad | CON/DEV | 2 | 3 | REP-04, DEMO-01 | Día ficticio de referencia con totales esperados calculados antes de correr; forma de referencia (no se cargan): caja ingresos ≈ Bs 12.454,50 de ingresos, ≈ Bs 4.410 de egresos, saldo ≈ Bs 8.044,50; caja ahorro ≈ Bs 2.040 verificada por separado (definir si el reporte general incluye ahorro) |
| IMP-01 | UAT incremental por milestone | A | Entrega | CON/DEV | 1 | 5 | DEMO-01 | UAT por milestone desde la demo del 18-dic, con datos ficticios de DEMO-01; acta por caso con el escenario usado. Sin corrida en paralelo (CTO, 10-dic) |
| KAR-03 | Registrar regularización de hojas hasta la fecha límite, sin bloqueo de la nueva gestión | A | Kardex | CON | 1 | 3 | DEMO-01 | Distingue compradas, regularizadas y faltantes; admite abonos parciales hasta la fecha límite de la gestión; 45 + 3 regularizadas a tiempo = elegible; el vehículo compra hojas de la nueva gestión en todo momento (DEC-04); tratamiento de abonos fraccionarios y post-plazo según contadora (pregunta 04); se prueba con vehículos y hojas ficticios, sin cargar kardex del sistema actual |
| REP-05 | **CANCELADO 15-dic (sin corrida en paralelo).** Asiento resumen diario exportable para el sistema actual | A | Reportes | CON | 1 | 2 | REP-02 | Por día, concepto, caja y fondo; importe = reportes del día; formato acordado con la contadora para la corrida en paralelo |
| QA-05 | Casos de prueba con los asientos guía del plan de cuentas | A | Calidad | CON/DEV | 2 | 2 | DEC-01 | Los asientos de las págs. 24–27 de la V1.0 en una tabla con códigos V1.1; cada caso cuadra; incluye los casos sin asiento; entrada de una prueba pgTAP |

_Total: 13 historias, 42 puntos._

---

### Correcciones de la contadora, 23-dic

Pedidas en la capacitación; sin puntos. Todas de Anett (CTO, 23-dic). Origen y avisos: [`respuestas-contadora-2026-12-23.md`](fuentes/respuestas-contadora-2026-12-23.md).

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| ID-05 | Número de radiomóvil en el vehículo (contadora, 23-dic) | M | Socios | CON | 2 | — | ID-02 | Solo en radiomóvil; no se repite entre activos; se busca por ese número. Hecho el 27-dic (`20270208400000` / 212): solo dígitos, sin ceros delante |
| OPE-03 | Otros ingresos: «Fondo auxiliar» en lugar de «Sin fondo» (contadora, 23-dic) | M | Tesorería | CON | 2 | — | DEC-42 | La opción se lee igual en pantalla, recibo e informes |
| OPE-04 | Egresos: el fondo sale del concepto, sin elegirlo (contadora, 23-dic) | M | Tesorería | CON | 2 | — | DEC-42 | Un egreso sin elegir fondo aparece en el informe por fondo correcto |
| CAT-04 | Afiliación con importe libre (contadora, 23-dic) | M | Catálogos | CON | 2 | — | CAT-02 | La contadora escribe el monto; recibo y asiento salen por ese importe |
| AHO-06 | Ahorro habitual por socio, propuesto en el siguiente pago (contadora, 23-dic) | M | Ahorros | CON | 2 | — | AHO-01 | El monto se ve antes de cobrar y se puede cambiar en ese cobro |
| AHO-07 | Depósito del ahorro al banco automático, con glosa y fecha modificables (contadora, 23-dic) | M | Ahorros | CON | 2 | — | CAJ-01, DEC-42 | Se edita antes de registrar; solo al banco de ahorros; no frena el cierre del día |
| COM-04 | Tres firmas en los comprobantes: Interesado, Autorizado y Responsable (contadora, 23-dic) | M | Comprobantes | CON | 2 | — | COM-01 | Egreso y otros ingresos, en el tamaño actual; el arqueo no cambia |
| ARQ-08 | Arqueo: el saldo baja a 0 al escribir los cortes (contadora, 23-dic) | M | Arqueos | CON | 2 | — | ARQ-01 | Dice cuánto falta, si cuadra o cuánto sobra; la base sigue calculando la diferencia |
| KAR-09 | Vehículo que ingresa a medio año: 4 hojas condonadas con permiso, o nivelar a fin de año (contadora, 23-dic) | M | Kardex | CON | 2 | — | DEC-42 | Tres ejemplos confirmados por la contadora dan lo mismo en el sistema |

## P2 · Obligaciones, Tesorería e Inventario

### F2-A Cartera y ahorros

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| CXC-03 | Consulta de cartera con enlaces a socio, vehículo, recibo y asiento | A | CxC | CON | 2 | 3 | CXC-02 | Navegación bidireccional obligación ↔ ficha ↔ comprobante ↔ asiento |
| CXC-04 | Alertas de vencimiento y antigüedad de cartera | A/M | CxC | CON | 2 | 3 | CXC-02 | Tramos por vencer, 1–30, 31–60, >60 días; fecha de corte reproducible; parcial vencido correcto |
| CXC-05 | Corregir o revertir cobros, conciliar auxiliar y estado de cuenta | A | CxC | CON | 2 | 3 | CXC-02 | Sin saldo negativo por sobrepago no clasificado; estado de cuenta exportable |
| CXP-03 | Vencimientos, alertas e historial de cuentas por pagar | A | CxP | CON | 2 | 3 | CXP-02 | Cada pago con responsable, origen y enlace contable; alerta de préstamos en $us por vencer |
| CXP-04 | Conciliación del auxiliar de CxP con la cuenta de control | A | CxP | CON | 2 | 2 | CXP-02 | Suma de pendientes = mayor al corte |
| SOC-01 | Ficha económica 360 del socio | A/M | Socios | CON | 2 | 5 | CXC-03, AHO-02 | Deuda propia, obligaciones a favor, ahorros, aportes, vehículos, kardex, sin compensar ni duplicar saldos |
| SOC-02 | Exportar resumen económico del socio | A | Socios | CON | 3 | 2 | SOC-01 | Totales por moneda y corte coinciden con auxiliares |
| AHO-02 | Consulta de saldo de ahorro, movimientos y cobertura | A | Ahorros | CON | 2 | 2 | AHO-01 | Reporte individual y general; cobertura = efectivo de caja de ahorro / pasivo |
| AHO-03 | Devolución anual de ahorros | A | Ahorros | CON | 1 | 3 | AHO-02, DEC-14 | Bloquea devolución mayor al saldo con `FOR UPDATE` (VAL-02); reduce pasivo sin gasto; recibo por afiliado; proceso masivo con control; devolución parcial autorizada si la política lo permite; sin compensar contra deudas. Se prueba con ahorros ficticios; el sistema no trae saldos anteriores al 28-dic y la pantalla lo avisa. Si la devolución 2026 cae el 28-dic o después (pregunta 07), se decide con el CTO cómo se hace |
| KAR-04 | Kardex: bloqueos, cambios de placa o titular y exportación | A | Kardex | CON | 3 | 2 | KAR-01 | Exportación PDF/Excel conserva filtros e historial |
| KAR-05 | Corregir o anular venta de hojas y recalcular cumplimiento | C | Kardex | CON | 2 | 2 | ROL-02 | No queda hoja computada de una operación anulada |
| ARQ-06 | Reapertura de arqueo por el administrador | A | Arqueos | ADM | 3 | 2 | ARQ-05 | Conserva versión anterior y nuevo cierre; bitácora identifica al ADM |
| QA-02 | Simulación del cap. 9 como prueba de aceptación (operaciones 1–6 y 9) | A | Calidad | DEV | 2 | 5 | CTB-02 | Reproduce caja, CxC, inventario y CxP del caso; las cifras parciales coinciden con el capítulo |
| ROL-03 | Reversión de registros históricos por el administrador | C | Correcciones | ADM | 2 | 3 | ROL-02 | Asiento inverso + correcto vinculados al original (900 − 900 + 200); no se revierte dos veces; periodo cerrado exige reapertura |
| APO-01 | Registrar aportes separados del ahorro | A | Ahorros | CON | 2 | 2 | CAT-01 | Clasifica según regla aprobada; no se mezcla con ahorro |

| CAN-01 | Entrega del Canastón por vehículo y gestión | A | Kardex | CON | 2 | 2 | KAR-02 | Solo vehículos elegibles; una entrega por vehículo y gestión (intento duplicado rechazado); se otorga al vehículo aunque cambie de dueño |

_Total: 16 historias, 44 puntos._

**Correcciones de la contadora, 23-dic** (sin puntos, de Anett):

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| CXC-06 | Plan de pagos (amortización) en Por cobrar (contadora, 23-dic) | M | CxC | CON | 2 | — | DEC-42 | Con cuotas; cobrar una baja la deuda y no crea un ingreso nuevo |
| CXC-07 | Mayor contable de cada deudor (contadora, 23-dic) | M | CxC | CON | 2 | — | CTB-04 | Los Mayores por persona suman el Mayor de la cuenta |
| CXC-08 | Pago único: cobrar una parte y poner nueva fecha al saldo (contadora, 23-dic) | M | CxC | CON | 2 | — | CXC-01 | Cobro y nueva fecha en una sola operación; la fecha anterior queda en la bitácora |

**Ajustes del CEO al informe contable, 23-dic** (sin puntos; detalle y orden en [`plan-28-dic.md`](plan-28-dic.md)):

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| CTB-12 | Glosa completa en los asientos automáticos | M | Contabilidad | DEV | 1 | — | CTB-02 | Concepto, semana, gestión, placa y comprobante con año; un egreso lleva lo que escribió la contadora |
| REP-08 | Libro Diario con el formato del CEO, hasta la gestión completa (incluye REP-07) | M | Contabilidad | CON | 1 | — | CTB-06 | Los tres asientos del ejemplo suman 1.150,00; un año de 60.000 asientos se consulta entero; el Excel llega a 20.000 asientos por archivo (más de eso, por trimestre o por mes) |
| REP-09 | Libro Mayor con el formato del CEO, por persona y vehículo (incluye CXC-07) | M | Contabilidad | CON | 1 | — | CTB-06 | Los Mayores por persona suman el Mayor de la cuenta |
| REP-10 | Sumas y Saldos según la V3 del CEO: subtotales sin compensar saldos, cuatro indicadores, expandir y contraer, y comprobación al pie | M | Contabilidad | CON | — | — | CTB-06 | Una cuenta con saldo deudor y otra acreedora del mismo grupo suman por separado; los totales Deudor y Acreedor coinciden |
| REP-11 | Libro Mayor según la V3 del CEO: columna D/A, resumen de la cuenta, «Sin fondo» y búsqueda | M | Contabilidad | CON | — | — | REP-09 | Buscar no cambia ningún saldo; el Excel lleva todos los movimientos del periodo |
| REP-12 | Encabezado formal, firmas con cargos y exportables de los tres libros | M | Contabilidad | CON | — | — | REP-10, REP-11 | Título, entidad, gestión, periodo y «Expresado en bolivianos (Bs)» en el orden del CEO, iguales en pantalla, papel y Excel |
| BAN-06 | Movimientos propios del banco: comisiones, intereses y egresos (incluye OPE-05) | M | Bancos | CON | 1 | — | BAN-01 | Comisión e interés se registran; el banco no queda en negativo |
| ROL-06 | El delegado solo mira; cobrar se puede habilitar | M | Acceso | ADM | 1 | — | ROL-04 | Apagado de fábrica; el control está en la base |
| CAJ-02 | Cambiar la fecha del pase a banco por fuerza mayor | M | Cajas | CON | 1 | — | ARQ-07 | Anula y registra otro enlazado, sin editar el asiento |
| OPE-06 | Garantías: recibir, devolver y retener | M | Operaciones | CON | 1 | — | OPE-01 | No se devuelve más de lo recibido; el saldo de 2140103 es la suma de las abiertas |
| CTB-13 | Cuentas de movimiento restringido y ajustes controlados | M | Contabilidad | CON | 2 | — | CTB-04 | Después de cada ajuste el detalle suma el saldo de la cuenta |

### F2-B Tesorería y conciliaciones

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| BAN-02 | Registrar o importar movimientos de extracto bancario | A | Bancos | CON | 2 | 3 | BAN-01 | No duplica movimiento importado; adjunta evidencia; importación CSV/Excel si hay formato (M), probada con un extracto ficticio |
| BAN-03 | Relacionar movimientos de banco y libros | A | Bancos | CON | 2 | 3 | BAN-02 | No concilia dos veces el mismo importe sin desglose |
| BAN-04 | Partidas de conciliación: comisión, error, depósito en tránsito | A | Bancos | CON | 2 | 2 | BAN-03 | Libros 15.000, extracto 14.500, tránsito 500: diferencia justificada 0 sin asiento duplicado (T11) |
| BAN-05 | Cierre, exportación y consulta de conciliación | A | Bancos | CON | 3 | 2 | BAN-04 | Conserva extracto, corte, responsable y versiones; ADM reabre |
| CONC-01 | Conciliación de auxiliares (CxC, CxP, ahorros, inventario) con cuentas de control | A | Contabilidad | CON | 2 | 3 | CXP-04, AHO-02 | Mismo corte y moneda; identifica el movimiento causante de cada diferencia |
| CTB-04 | Ajustes y reclasificaciones controladas | A | Contabilidad | CON | 3 | 3 | CTB-06 | Asiento balanceado con glosa y respaldo; solo periodo permitido |

| CTB-07 | Cambio de versión del plan de cuentas con tabla de equivalencias | A | Contabilidad | CON | 2 | 3 | CTB-01, DEC-01 | Función para el futuro, probada con dos planes ficticios (no hay plan v0 cargado). Asiento de traspaso por cuenta y auxiliar a inicio de mes; mayor y auxiliares concilian antes y después; asientos anteriores intactos |

_Total: 7 historias, 19 puntos._

### F2-C Inventario y moneda extranjera

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| INV-02 | Kardex valorizado por producto | A | Inventario | CON | 2 | 3 | INV-01, DEC-07 | Stock y valor reproducibles desde movimientos; método aprobado |
| INV-03 | Conteo físico, stock mínimo y ajustes autorizados | A | Inventario | CON | 3 | 3 | INV-02 | Sin stock negativo ni ajustes silenciosos; alerta de mínimo |
| INV-04 | Ajuste de valoración del inventario: corregir cuánto vale un artículo sin cambiar sus unidades | M | Inventario | CON | — | — | INV-03 | El kardex del artículo y el Mayor coinciden después del ajuste; exige motivo |
| EXT-01 | Spike: acceso al servicio web de indicadores del BCB | A/P | Integraciones | DEV | 2 | 2 | — | Evidencia de consulta real o bloqueo documentado (WSDL, permisos, CIEX 6/2026) |
| EXT-02 | Tipo de cambio USD/BOB automático por fecha | A | Integraciones | DEV | 2 | 3 | EXT-01, DEC-08 | Guarda valor y fuente; operación conserva su TC histórico |
| EXT-03 | Valor diario de la UFV | M/P | Integraciones | DEV | 4 | 2 | EXT-01 | UFV de fin de semana usa el valor del día; no se confunde con USD |
| EXT-04 | Validación del valor diario y contingencia manual | A/M | Integraciones | CON | 2 | 2 | EXT-02 | Falla del servicio: advertencia y carga manual con evidencia; nunca inventa (T13) |
| FX-02 | Diferencia de cambio y reexpresión de saldos en moneda extranjera | A | Moneda | CON | 2 | 5 | FX-01, DEC-08 | Pago de CxP $us con TC distinto genera diferencia de cambio; reexpresión al cierre con una línea por auxiliar (persona/obligación) para que el auxiliar en Bs siga conciliando |

_Total: 7 historias, 20 puntos._

---

## P3 · Planillas, EEFF y Cierre

### F3-A Planillas

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| PLA-01 | Trabajadores, conceptos y parámetros normativos por vigencia | A/P | Planillas | CON | 2 | 5 | DEC-09 | SMN, tasas, topes, RC-IVA y UFV con vigencia; la contadora edita vigencias; el SMN no reemplaza el haber básico contractual; historial de cambios |
| PLA-02 | Cálculo mensual, aprobación, boletas e historial | A | Planillas | CON | 2 | 5 | PLA-01 | Sin duplicar trabajador/periodo; errores por fila; exporta planilla salarial, patronal y tributaria en Excel y PDF |
| PLA-03 | Contabilización y pago de planillas | A | Planillas | CON | 2 | 3 | PLA-02 | Reconocer: gasto vs líquido + obligaciones; pagar no genera nuevo gasto; concilia con CxP |
| PLA-04 | Aguinaldo y finiquito a partir de las planillas (CEO, 22-dic) | A | Planillas | CON | 2 | — | PLA-02 | Aguinaldo en la misma boleta de pago; finiquito en el formato del Ministerio de Trabajo, en hoja; cifras con los meses de origen; la contadora aprueba antes de imprimir |

_Total: 3 historias, 13 puntos._

### F3-B Activos y estados financieros

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| ACT-01 | Registro de activos fijos | A | Activos | CON | 2 | 3 | CTB-02 | Código, categoría, fecha, costo, ubicación, responsable, estado; alta enlaza compra y asiento; terrenos no se deprecian |
| ACT-02 | Depreciación por periodo | A | Activos | CON | 2 | 3 | ACT-01 | No duplica la del periodo; valor neto rastreable (8.000, 4 años: 2.000/año) |
| ACT-03 | Altas, bajas, transferencias y reportes de activos | A | Activos | CON | 3 | 3 | ACT-02 | Historial conservado; asiento solo cuando corresponde |
| EF-01 | Balance General | A | EEFF | CON | 1 | 3 | CTB-06 | Activo = Pasivo + Patrimonio; auxiliares conciliados |
| EF-02 | Estado de Resultados | A | EEFF | CON | 1 | 3 | CTB-06 | Ingresos − costos − gastos = excedente/déficit |
| EF-03 | Estado de Flujo de Efectivo | A | EEFF | CON | 2 | 5 | CTB-06 | Operación, inversión, financiamiento; transferencias propias excluidas; concilia caja y bancos |
| EF-04 | Estado de Cambios en el Patrimonio | A | EEFF | CON | 3 | 2 | EF-01 | Saldo inicial + resultado + movimientos = final |
| EF-05 | Notas a los estados financieros | A | EEFF | CON | 3 | 2 | EF-01 | Texto por periodo vinculado al estado |
| EF-06 | Indicadores financieros y sindicales | A | EEFF | CON | 3 | 3 | EF-01 | Liquidez, endeudamiento, margen, cobertura de ahorros, cumplimiento de hojas, con denominador y corte definidos |
| EF-07 | Reportes detallados y resumidos | A | EEFF | CON | 3 | 2 | CTB-06 | Filtros por tipo, periodo, concepto y fondo |
| EF-08 | Exportación de libros y reportes en PDF y Excel | A | EEFF | CON | 2 | 2 | EF-01 | Totales exportados = pantalla |
| CC-02 | Informe económico a las bases por fondo / centro de costo | A | Reportes | CON | 1 | 3 | CC-01, EF-07 | Dos versiones con los mismos totales: **resumen** de una página con subtotales para presentar a las bases y **detalle** por documento para los fiscalizadores. Periodo libre (mes, bimestre, trimestre); saldo anterior, ingresos, egresos, saldo final y resultado por fondo; lo que sale de caja sin ser gasto va en su propia sección; agrupa por cuenta contable; totales = libros; PDF y Excel ([`archivos-ceo-2026-12-20.md`](fuentes/archivos-ceo-2026-12-20.md)) |
| QA-04 | Simulación completa del cap. 9 (planilla, activos, cierre, EEFF) | A | Calidad | DEV | 1 | 3 | EF-03, PLA-03, ACT-02 | Sumas 52.970; saldos 39.270; excedente 2.070; activo 33.520; pasivo 1.650; patrimonio 31.870 |

| EF-10 | Plantillas de EEFF y mapeo cuenta → rubro | A | EEFF | CON | 1 | 3 | CTB-01 | Un solo plan con equivalencias de presentación (DEC-12); alerta de cuentas con saldo sin rubro o duplicadas; cambiar el mapeo no altera emisiones anteriores (DEC-23) |

_Total: 14 historias, 40 puntos._

### F3-C Cierre de gestión y entrega

| ID | Título | Tipo | Módulo | Rol | Pri | Est | Depende | Criterio de aceptación |
|---|---|---|---|---|---|---|---|---|
| CTB-09 | Apartado «Ajustes y cierre de gestión» | A | Contabilidad | CON | 1 | 5 | CTB-04, CTB-06 | Seis pasos en orden, del balance preliminar a la apertura; el sistema propone y la contadora contabiliza; cada tipo de ajuste se habilita o se apaga; balance preliminar + ajustes = balance ajustado ([`plan-cierre-gestion.md`](plan-cierre-gestion.md)) |
| EF-32 | Emisión de los estados financieros revisados, solo del superadministrador | A | EEFF | ADM | 1 | 3 | EF-01, CTB-05 | La contadora ve los preliminares marcados y no los exporta por ningún camino; emitir exige gestión cerrada, revisión aprobada y nombre y matrícula de quien firma por QUIVO; la versión emitida no cambia |
| EF-34 | Columna con las cifras del año anterior en los estados financieros definitivos | M | EEFF | ADM | — | — | EF-32 | Las cifras del año anterior son las emitidas; para aprobar un año hay que emitir antes el anterior, si tiene asientos; sin movimientos ese año, una sola columna |
| CTB-05 | Cierre de gestión y apertura de la siguiente | A | Contabilidad | ADM/CON | 1 | 5 | EF-02, KAR-02 | Traslada saldos patrimoniales; resultados y kardex nuevo en cero; reapertura solo ADM con bitácora |
| COM-02 | Respaldos adjuntos, comprobantes anulados y versiones | A | Comprobantes | CON | 3 | 3 | COM-01 | Desde el recibo se llega al asiento y a la operación; anulados visibles |
| BEN-01 | Beneficios a socios (bonos de cumpleaños y otros) | M/P | Socios | CON | 4 | 3 | DEC-04 | Evita pago duplicado; reglas e importes aprobados |
| DASH-01 | Tablero de saldos y alertas | M | Reportes | CON | 4 | 3 | EF-01 | Cada cifra abre su detalle; no reemplaza EEFF |
| SEG-01 | Administración de usuarios, roles y permisos | A | Seguridad | ADM | 2 | 2 | ROL-01 | Desactivar usuario sin perder historial; pruebas de servidor deniegan accesos |
| SEG-02 | Protección de bitácora, datos personales y respaldos | A | Seguridad | DEV | 2 | 3 | AUD-01 | Ni ADM borra historial; exportaciones de datos personales registradas; revisar quién tiene acceso de dueño a la base: puede saltarse los triggers del libro |
| SEG-04 | Archivo de gestiones anteriores | A | Seguridad | ADM | 4 | 2 | CTB-05, DEC-11 | No se retira de la base activa sin copia verificada |
| IMP-02 | Manual, capacitación presencial y acta de aceptación | A | Entrega | DEV | 1 | 3 | todo | Acta firmada por responsables; módulos cotizados probados con datos ficticios; manual con capítulo de puesta en marcha del sistema vacío (CFG-01) |

_Total: 10 historias, 32 puntos._

---

## P4 · Decisiones de negocio (contadora / finanzas)

Respondidas por el CEO el 10-dic-2026 («Respuestas definitivas para la base de datos» v2.0). Lo marcado *pendiente* se pregunta a la contadora con la «Guía de consultas» del CEO (número de pregunta entre paréntesis). Un pendiente se modela como **parámetro**, nunca como valor inventado.

| ID | Estado | Respuesta del CEO (resumen) | Pendiente con la contadora | Bloquea |
|---|---|---|---|---|
| DEC-05 | Definida | Año calendario, configurable por gestión. Cumplimiento **por vehículo** (placa). Mínimo 48 aunque haya 53 semanas, configurable. Hoja Bs 90 por vigencia. Sin máximo ni deuda semanal | Confirmar fechas de la gestión (01) | AUX-01, KAR-02 |
| DEC-04 | Parcial | **Sin bloqueo de la nueva gestión**: las 48 hojas solo condicionan el Canastón (premio por vehículo). Sin exenciones. Abonos parciales hasta una fecha límite que cambia cada año. Cambio de dueño: el cumplimiento sigue al vehículo | ¿Faltante = CxC o solo importe para el premio? Abonos fraccionarios, post-plazo, altas a mitad de gestión (02–05) | KAR-02, KAR-03, CAN-01 |
| DEC-13 | Definida | Opción B: fondos/proyectos como dimensión analítica, sin caja propia. Catálogo abierto. Única caja separada: ahorro | Lista vigente y columnas del informe por fondo (09–10) | CC-01, CC-02 |
| DEC-14 | Parcial | Pasivo individual, recibo separado, voluntario y variable (Bs 10 habitual), sin intereses, sin compensar contra deudas. Devolución en diciembre, sin fecha fija. Retiro parcial probable | **Fecha de devolución 2026** (si es ≥ 28-dic, AHO-03 sube al MVP); quién registra el ahorro en el cobro conjunto; retiros parciales (06–08) | MIG-02, AUX-01, AHO-03 |
| TAX-00 | Parcial | No emite facturas (práctica, sin respaldo documental aún). Retenciones: la contadora las captura a mano con respaldo; catálogo de impuestos con tasa y vigencia; nada automático | Cuenta 21304, régimen ante el SIN, ejemplo de retención (17–20) | CTB-02, OPE-02 |
| DEC-03 | Definida (precios pendientes) | AUX solo: hoja, frecuencias, reposición, panters, letreros, emitir y reimprimir. No ahorro aparte, compras, egresos, ajustes ni anulaciones. Ningún precio en código | Solo estructura: tipos de concepto, quién los cobra, qué cambia por vigencia (12–14). Los precios reales los carga el sindicato en CFG-01; las pruebas usan precios ficticios | CAT-01, AUX-01..05 |
| DEC-06 | Parcial | USD 100 y 50; Bs 200 a 0,10; configurables. Recibo: propuesta de ticket térmico | Otras denominaciones, formatos de arqueo y recibo (15–16); impresora y ancho con Anett | ARQ-01/02, COM-01 |
| DEC-10 | Definida | 3 roles. El ADM puede ser el delegado de Hacienda. La contadora cuenta y firma el arqueo; el ADM supervisa si quiere | — | ROL-01, ARQ-01/02 |
| DEC-18 | Definida | Solo efectivo al arranque. QR futuro, a cuenta institucional | Banco y cuenta cuando se active QR | AUX-01 |
| DEC-15 | Definida | Vercel gratis y Supabase gratis por el momento; sin planes Pro (CTO, 10-dic). Riesgo de uso comercial en Vercel Hobby: `arquitectura.md` §8 | — | DEV-03 (≈ 20-dic) |
| DEC-16 | Definida como capacidad | No se fija ahora: la contadora crea y clasifica cada concepto con reglas versionadas | Criterios de clasificación (11) | CAT-01, OPE-01 |
| DEC-07 | Propuesta | Inventario permanente, promedio ponderado móvil | Aprobación del método, ajustes y reporte (21–22) | INV-01, INV-02 |
| DEC-08 | Parcial | Fuente BCB; una tasa contable por fecha; tasa real aparte; integración BCB requerida con alternativa manual | Serie exacta y tratamiento de diferencias de cambio (23–24) | FX-01, EXT-02, FX-02 |
| DEC-01 | **Cambió** | No se exporta el plan actual tal cual: QUIVO propone un plan completo que aprueba la contadora. **Responsable: CTO** (reasignado desde Anett el 10-dic). Enfoque: evolución del plan actual (misma codificación de 7 dígitos, corrección de imputaciones), ver [`plan-cuentas.md`](plan-cuentas.md). Meta: aprobado el 20-dic. El catálogo del sistema actual es solo referencia de diseño; el plan se entrega como plan modelo importable, no precargado | Correcciones a la propuesta, catálogo completo o manual (25–26) | CTB-01, CTB-03, CTB-07 |
| DEC-24 | Pendiente | **1-ene-2027:** hoy es ingreso del día del cobro (respuesta del 21-dic del CEO y de Anett; falta validar su efecto en el cierre). Ya se vende por adelantado toda la frecuencia de la gestión, así que hay que confirmarlo antes de diciembre de 2027. Propuesta V1.0: las hojas y frecuencias de 2027 cobradas antes del 1-ene son anticipo (`2150101`). Sin respuesta al 22-dic se usa esa propuesta, con pase a ingreso el 1-ene | ¿Ingreso o anticipo? ¿Pase único o por semana? | Reglas contables de HR y frecuencias |
| DEC-25 | Pendiente | Reparto histórico de la hoja: 57/18/3/6/6. El reparto no crea más ingreso | Vigencia para 2027 y fondo de los demás conceptos. CEO (20-dic): la nivelación se reparte y la frecuencia no; falta que la contadora lo confirme | CC-01, CC-02 |
| DEC-28 | Pendiente | Sin respuesta al 22-dic: una caja compartida por moneda, con lo cobrado por usuario en el arqueo | ¿Una caja compartida o una por persona? ¿Cómo entrega el dinero la auxiliar? ¿Qué es la «Caja Chica»? | ARQ-01/02, REP-04, BAN-01 |
| DEC-26 | Pendiente | Revisión del plan V1.1: seis códigos cambiados, dos cuentas nuevas y cuentas inactivas | Qué activar desde el 28-dic; de quién es el dinero del FAS, seguro social, Pro-Canastón adicional, cuota mortuoria y aportes de línea | DEC-01, CFG-01 |
| DEC-02 | Parcial + ampliación | Cierre 31-dic; saldos conciliados los primeros días de enero; apertura provisional solo autorizada. **Pide migrar 3–5 años de historia** (fuera de la cotización, ver §P5) | Solo reglas y formato: formato de entrega de saldos, qué es «conciliado», cuándo se admite apertura provisional, plazo tras el cierre (27–32). No se piden saldos reales | CTB-03, MIG-*, P5 |
| DEC-17 | Sin respuesta | Estructura de préstamos en dólares en CxP aprobada. Ya no se pide el estado ni el saldo real: si existen, los registra el sindicato | Solo reglas: capital e intereses por separado, datos del préstamo, tratamiento de mora y de diferencia de cambio (33–34) | CXP-01, FX-02 |
| DEC-11 | Definida | ≥ 5 años en la nube QUIVO; luego respaldo entregado al Sindicato, ≥ 10 años en total. ADM y CON piden copias; ADM restaura | Plazo legal y custodio local (38) | SEG-03, SEG-04 |
| DEC-12 | Definida | No hay tercer plan. Un plan oficial con equivalencias de presentación | — | CTB-01, EF-10 |
| DEC-09 | Parcial | Plantilla `QUIVO_Planillas_Salariales_Bolivia_2026.xlsx` (no está en el repo). Parámetros por vigencia, contrato y novedades separados | Régimen, bono de antigüedad, formatos oficiales (35–37) | PLA-01..03 |

DEC-19 a DEC-22 (identificadores, bitácora, motor, parametrización) confirman lo que ya dice [`arquitectura.md`](arquitectura.md). Lo nuevo: búsqueda principal por placa y `parametro_gestion`.

## P5 · Ampliaciones pedidas el 10-dic (fuera de la cotización, **no aprobadas**)

No entran en Linear ni en el calendario hasta que el CEO y el CTO aprueben alcance, costo y fechas.

| ID | Ampliación | Recomendación |
|---|---|---|
| MIG-H0 | Spike: inventariar la base del sistema actual (`kallpalla2025`, SQL Server 2005). Restaurar una copia en un entorno aislado y medir gestiones disponibles, tablas, calidad y mapeo de cuentas | Hacer primero (est. 3). Sin esto, cualquier fecha para 3–5 años es inventada |
| MIG-H1 | Migración histórica de 3–5 gestiones | Después del corte contable (febrero–marzo). Historia de **solo lectura**, con los códigos del legado y la tabla de equivalencias; no se recontabiliza. Estimar después de MIG-H0 |
| DEC-23 | Módulo de EEFF con revisión y auditoría (EF-09 a EF-31: trazabilidad, controles, observaciones, simulación, notas versionadas, acceso profesional externo) | El núcleo ya está cubierto o es barato: EF-10 (mapeo) entra en F3-B; EF-11/12 (precedentes y dependientes) salen de los vínculos operación ↔ asiento que ya exige el modelo; EF-14 se apoya en CONC-01. El resto (observaciones, evidencia, simulación, notas versionadas, emisión versionada, acceso externo con caducidad) es un proyecto aparte, posterior a la entrega de febrero, con estimación propia. No cambia el esquema del MVP |
