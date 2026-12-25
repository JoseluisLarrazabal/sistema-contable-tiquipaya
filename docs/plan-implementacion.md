# Plan — Sistema Contable Sindicato Mixto de Transportistas Tiquipaya (QUIVO)

> **Documento histórico, de antes del 21-dic.** Lo que rige es el plan único, [`plan-28-dic.md`](plan-28-dic.md): todo entra al 28-dic y nada queda para enero.

## Contexto
QUIVO/Barnowl cotizó (QV-TIQ-CONT-2026-11, anticipo 30 % ya cobrado, recibo egreso Nº 1711) un sistema contable integral para el sindicato, que hoy usa "Contabilidad Visual" (VFP + SQL Server 2005, BD `kallpalla2025`). Material leído (todo en `Documentos sobre los cuales determinar.../`):
- Chat equipo (CEO Angel, pasante Anett, CTO Jose Luis): aclaraciones de negocio 22-nov → 9-dic.
- 9 capítulos de formación contable del CEO (casos ch. 9 = test de aceptación con cifras).
- Backlog de la pasante (`Backlog_Sistema_Contable_Sindicato_120.docx`).
- Revisión del CEO v2.0 (`QUIVO_Sis Cont_Especificacion Funcional Backlog Revision Angel.pdf`, 22 pp.).
- Formatos reales: hoja de ruta, recibo ahorro, venta materiales, 4 reportes diarios; catálogo de ~104 conceptos de cobro con precios; mapeo operación→cuenta del legado; capturas del legado; informe financiero SMTT (8 diap.); foto arqueo real; variables y flujo de planillas.

Plazo pedido: CEO usa desde semana 14-dic; contadora desde **28-dic**. Cotización estimó 4–6 semanas → conflicto. Decisión CTO: **MVP operativo + contable núcleo al 28-dic**; resto en enero. Stack decidido: **Next.js + Supabase**. Entregables: `docs/*.md` en repo nuevo + Linear (equipo `SIS` ya creado, vacío) armado profesionalmente (home, proyectos, milestones, labels, issues, documentos).

## Diagnóstico (contenido que irá a `docs/evaluacion-contable.md`)
Naturaleza: entidad sin fines de lucro, recaudación masiva en efectivo (≈26–27 k hojas/año × Bs 90 ≈ Bs 2,4 M; ingresos ≈ Bs 3,7 M/año), activos inmobiliarios ≈ Bs 14 M, CxP en USD (préstamos $us 38.000), CxC socios en M/E. Riesgo dominante = **custodia de efectivo y fondos de terceros (ahorros)**, no complejidad contable.

Hallazgos senior (más allá de backlog pasante y revisión CEO):
1. **Centros de costo / fondos ausentes en ambos backlogs.** El informe real se rinde por Administración, Pro-Canastón, Pro-Deporte, Pro-Festividad, FAS; hay cobros con destino (pro-canastón Bs 140). El legado tiene "Fondos" y "Presupuesto". Sin dimensión centro de costo en la línea de asiento no sale el informe a las bases. → agregar `CC-01..03`.
2. **"Financiero ≠ económico"** (CEO): el reporte que la contadora usa a diario es caja/percibido (Reporte Gral Ingresos y Egresos, Resumen de Ingresos, Reporte de Ahorro). El MVP debe reproducir esos 4 reportes **antes** que EEFF devengados.
3. **Catálogo de conceptos, no "5 operaciones".** Reportes diarios muestran hoja, frecuencia radio móvil, cambio de herramienta, reposición, materiales, seguro social Bs 10, derecho de trabajo, cuota sindical, afiliaciones, alquileres, garantías. Modelo: `concepto_cobro` + tarifa con vigencia + regla contable; AUX opera sobre conceptos habilitados para su rol.
4. **Numeración correlativa por serie (HR, MV, AH, egreso, ingreso, traspaso) continuando la del legado** (HR 18705, AH 15904, MV 3441, EG 1711), sin saltos, anulados visibles; monto en letras en recibos.
5. **Moneda extranjera real**: CxP $us, CxC M/E, caja $us 60 → diferencia de cambio, reexpresión al cierre, 4 arqueos (ingresos Bs/USD, ahorro Bs/USD). BCB: en MVP tasa manual con evidencia (EXT-04); integración = spike.
6. **Tributario no tratado en ningún documento** (los capítulos dicen "sin impuestos"): retenciones IUE/IT por pagos a no facturadores (ej. "servicios de controles y tiqueos" Bs 400 pagado a persona), IVA/IT sobre alquileres y venta de materiales, obligación de facturar. → decisión pendiente con contadora (`TAX-00`, tipo P); motor de reglas debe admitir líneas de impuesto sin rediseño.
7. **Go-live 28-dic cae en cierre de gestión** (devolución anual de ahorros, regularización de hojas, aguinaldos). Recomendación: legado cierra 2026; sistema nuevo arranca con **saldos de apertura aprobados** + kardex 2026 migrado por vehículo (necesario para regularización) y **corrida en paralelo** 2–4 semanas. Gestión del sindicato parece 15-ene→15-ene (informe SMTT) vs año calendario: confirmar.
8. **Integridad del sistema actual es baja** (informe SMTT: ingresos 2025 difieren Bs 103,73 del total; fila Administración difiere Bs 437.011,11; dos pagos "fotocopias" mismo día con importes distintos). Justifica controles server-side, idempotencia y conciliación auxiliar↔mayor por construcción.
9. **Multi-sindicato posible** (CEO: "no sabemos con otros") → `org_id` + RLS desde el día 1 (costo marginal hoy, migración cara después).
10. **Préstamos a afiliados, cuota mortuoria, garantías de departamentos, excedentes de cooperativa** aparecen en el mapeo del legado: son CxC/fondos de terceros, no ingresos.
11. Seguridad: credenciales del legado (`sa`) circulan por WhatsApp → no versionar el chat; rotar al migrar.

## Evaluación de backlogs (contenido de `docs/evaluacion-backlog.md`)
Tabla por apartado: backlog pasante → revisión CEO v2.0 → corrección senior final → ID final.
- Pasante — aciertos: validaciones transversales VAL-01..12, reversión sin borrar, no deuda semanal, BCB marcado pendiente, no bloquear todo saldo negativo.
- Pasante — errores: contradicción ADM exclusivo vs CON corrige mismo día; AUX compra inventario y no vende materiales; sin identidad estable (placa como clave); CxC/CxP genéricas (justo el dolor de la contadora); arqueo sin apertura/cierre/supervisor; CTB-02 de una sola línea; sin comprobantes/numeración/impresión; sin bitácora, respaldos, migración ni criterios de aceptación medibles; sin prioridad ni estimación.
- CEO v2.0 — se adopta como base (roles ADM/CON/AUX, identidad estable, ficha 360, kardex anual, CxC/CxP con aplicaciones, 2 arqueos, motor versionado, T01–T14, simulación ch. 9). Brechas que agrega el senior: puntos 1–10 del diagnóstico + corte MVP explícito (el CEO "no compromete calendario" pero exige 28-dic) + supervisor en arqueo (pedido en chat, no en v2.0) + periodicidad mensual de flujo (chat) + 3 planes de cuentas (pruebas/oficial/externos, chat) + DoD técnico (tests de BD, RLS negativo, CI).

## Arquitectura (contenido de `docs/arquitectura.md`)
- **Next.js (App Router, TS) en Vercel + Supabase Postgres (región sa-east-1) + Supabase Auth.** UI shadcn/ui. Impresión de recibos/comprobantes por CSS `@page` (media carta/térmica); Excel con exceljs; PDF de reportes vía impresión del navegador en MVP.
- **La lógica contable vive en Postgres**, no en el frontend: funciones `SECURITY DEFINER` (`registrar_operacion`, `corregir_operacion`, `anular_operacion`, `revertir_asiento`, `cerrar_arqueo`, `cerrar_periodo`) en una transacción; `idempotency_key` único por operación (T04); correlativos con fila contador bloqueada por serie (`SELECT … FOR UPDATE`); trigger diferido Debe=Haber por asiento; asientos y líneas inmutables (trigger bloquea UPDATE/DELETE salvo transición de estado por función); bitácora append-only por trigger genérico (campos de CEO §04).
- **Modelo**: `org`, `usuario_rol` (ADM/CON/AUX; lectura "directiva" pendiente), `persona` única con roles socio/proveedor/trabajador/cliente (evita duplicar), `vehiculo` + `titularidad` con vigencia, `concepto_cobro` + `tarifa` (vigencia) + `regla_contable` versionada (multi-línea, condiciones moneda/medio), `plan_cuentas` (versiones pruebas/oficial/externos) + `cuenta` (código jerárquico, naturaleza, imputable, requiere_auxiliar, moneda), `centro_costo`, `operacion` + `operacion_linea`, `comprobante` (serie, número), `asiento` + `asiento_linea` (cuenta, debe, haber, moneda, importe_me, tc, centro_costo, persona auxiliar), `kardex_hoja` (vehículo, gestión, semana, tipo compra/regularización; único parcial por vehículo-gestión-semana no anulado), `obligacion` (CxC/CxP) + `aplicacion_pago`, `producto` + `movimiento_inventario`, `caja` (ingresos/ahorro × moneda) + `cuenta_bancaria`, `arqueo` + `arqueo_conteo`, `periodo`/`gestion` (abierto/en revisión/cerrado), `tipo_cambio` (fuente, evidencia), `audit_log`.
- Auxiliares (ahorro por socio, CxC, CxP) = suma de `asiento_linea` por persona sobre cuenta de control → concilian con mayor por construcción; `obligacion` aporta documento/vencimiento.
- Dinero `numeric(18,2)`, TC `numeric(18,6)`, zona `America/La_Paz` ("mismo día" = fecha real de creación).
- RLS por `org_id` + rol; AUX solo invoca funciones de registro (T01). Endpoints = RPC; server actions no reimplementan reglas.
- Calidad: migraciones SQL versionadas (`supabase/migrations`), tests de BD (pgTAP) con simulación ch. 9 completa como test de aceptación (cifras: sumas 52.970, saldos 39.270, excedente 2.070, activo 33.520), T01–T14 automatizados; CI GitHub Actions (typecheck, lint, test con `supabase start`, build) + branch protection.
- Costos a aprobar por CTO (regla 14): Supabase Pro (~US$25/mes, backups diarios) y Vercel Pro (~US$20/mes; Hobby no admite uso comercial). Se documenta, no se contrata en esta tarea.

## Backlog y milestones (contenido de `docs/backlog.md` → Linear)
IDs del CEO v2.0 conservados + nuevos senior (`CC-*`, `CON-CAT-*`, `NUM-*`, `MIG-*`, `REP-*`, `TAX-*`, `FX-*`, `DEV-*`). Cada historia: rol, datos, automático, validaciones, criterio de aceptación, prioridad, estimación (puntos), dependencia, etiqueta C/A/M/P.

**Proyecto 1 — MVP Go-Live (9 → 28-dic)**
- M0 Fundaciones (9–12 dic): DEV-01 repo/CI/Supabase; DEV-02 esquema núcleo + RLS; CTB-01 plan de cuentas (versión pruebas); CTB-02 motor de reglas multi-línea; AUD-01 bitácora; ROL-01 roles; NUM-01 correlativos; test simulación ch. 9 (núcleo).
- M1 Recaudación (12–18 dic, demo CEO): ID-01/02 socios-vehículos-titularidad; CON-CAT-01 conceptos+tarifas con vigencia; AUX-01..06 (/register sobre conceptos); AHO-01, APO-01 (recibo AH separado); KAR-01..03; COM-01 recibos imprimibles con monto en letras; CC-01 centro de costo en reglas.
- M2 Caja y cierre diario (18–23 dic): egresos CON; transferencias caja↔banco; ARQ-01..05 (4 arqueos, responsable + supervisor); ROL-02/03 corrección mismo día / reversión; REP-01..04 los 4 reportes que hoy usa la contadora (gral. ingresos, resumen, ahorro, ingresos-egresos); FX-01 TC manual con evidencia.
- M3 Contabilidad núcleo + migración + UAT (21–27 dic): CTB-03 apertura desde Excel; CTB-04 ajustes; CTB-diario/mayor/sumas y saldos; CXC-01/02, CXP-01/02 núcleo (dolor declarado de la contadora); MIG-01..04 (socios, vehículos, saldos de ahorro por socio, kardex 2026 por vehículo, obligaciones abiertas, correlativos); SEG-03 respaldo + restauración probada; IMP-01 UAT con contadora; go-live 28-dic con corrida paralela.

**Proyecto 2 — Obligaciones, Tesorería e Inventario (ene sem. 1–3)**: CXC-03..05, CXP-03..04, ficha 360 SOC-01/02, BAN-01..05, CONC-01, INV-01..03, AHO-02/03 (devolución anual), KAR-04/05, EXT-01..04 BCB/UFV, FX-02 diferencia de cambio/reexpresión, ARQ-06.

**Proyecto 3 — Planillas, EEFF y Cierre de gestión (ene sem. 3 → feb)**: PLA-01..03 motor salarial parametrizable por vigencia (SMN, tasas, UFV, RC-IVA; contadora edita vigencias), ACT-01..03, EF-01..08 + CC-02 informe económico por centro de costo, CTB-05 cierre/apertura de gestión, BEN-01, DASH-01, SEG-01/02/04, IMP-02 manual + capacitación + acta.

**Proyecto 4 — Decisiones de negocio (contadora/finanzas)**: issues tipo P bloqueantes con dueño Angel/contadora y fecha límite: plan de cuentas oficial + saldos de apertura (bloquea M3), tarifas de frecuencias/reposición, regla de regularización (reconocimiento CxC), denominaciones USD, política de valorización de inventario, formato planilla, tasa BCB aplicable, TAX-00 tratamiento tributario, gestión 15-ene vs calendario, roles directiva/delegados, retención de respaldos, 3er plan de cuentas "externos" (qué es).

Corte explícito: si al 23-dic M3 no tiene plan de cuentas oficial + saldos de apertura aprobados, el go-live 28-dic se limita a recaudación + cajas + reportes diarios (contabilidad en paralelo con legado). Esa regla va en el documento y en el proyecto Linear.

## Ejecución (tras aprobar)
1. `git init` en `/home/shadowfreak/Documents/Sistema Contable Tiquipaya`, rama `docs/propuesta-inicial`. `.gitignore`: carpeta `Documentos sobre los cuales.../` (327 MB, exes, chat con credenciales y datos personales), `.env*`, `node_modules`.
2. Chairman escribe en `docs/`: `evaluacion-contable.md`, `evaluacion-backlog.md`, `arquitectura.md`, `backlog.md`, `decisiones-pendientes.md`, `plan-implementacion.md` (este plan, regla 8), `handoff.md` (con sección de reanudación, regla 8.b).
3. Crítica adversarial con subagente **Opus** (contexto limpio) sobre `arquitectura.md` + `backlog.md` (decisiones irreversibles: modelo de ledger, multi-org, corte MVP). Chairman aplica hallazgos válidos.
4. Linear vía subagente **Sonnet** con `docs/backlog.md` como fuente única: labels (grupos Módulo, Tipo C/A/M/P, Capa db/api/ui, Riesgo sensible), 4 proyectos con fechas y lead, milestones M0–M3 y fases, ~90 issues con descripción legible + criterios de aceptación + "Agent notes", prioridades, estimaciones, relaciones de bloqueo; documentos Linear (evaluación contable, evaluación backlog, arquitectura) vinculados a proyectos; Home con secciones/pins (MVP, decisiones pendientes, documentos). Sin asignar personas (CTO asigna a Anett).
5. Chairman verifica Linear (list_projects/list_milestones/list_issues: conteo por proyecto = backlog.md, sin duplicados, milestones con issues).
6. Crear repo GitHub **privado** con `gh`, push, PR de docs (commit `docs:`; solo docs → sin gate de revisión). Merge requiere confirmación CTO (no hay checks aún).

## Verificación
- Cada ID de `backlog.md` existe una vez en Linear y en el milestone correcto (script de conteo sobre `list_issues`).
- `evaluacion-backlog.md` cubre los 12 apartados de la cotización y cada historia del backlog pasante tiene destino (mantener/sustituir/eliminar).
- Cifras citadas (ch. 9, informe SMTT, reportes) cotejadas contra los TXT extraídos en scratchpad.
- `git status` limpio; `git check-ignore` confirma carpeta de fuentes ignorada; nada con `sucreb`/CI en el repo (`git grep`).

## No incluido / no verificado
- No se escribe código de producto en esta tarea (solo propuesta, docs y Linear).
- Normativa tributaria y laboral boliviana 2026 no verificada en fuente oficial: queda como decisión P con la contadora.
- Acceso real al servicio BCB no probado (spike EXT-01).
