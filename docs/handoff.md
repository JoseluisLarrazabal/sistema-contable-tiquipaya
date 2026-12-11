# Handoff — Sistema Contable SMTT

Documento vivo. Se actualiza al cerrar cada iteración o PR.

## Reanudación (leer primero)

| | |
|---|---|
| Hito activo | Arrancar M0 Fundaciones (atrasado: era 9–12 dic) |
| Plan | [`plan-implementacion.md`](plan-implementacion.md) |
| Estado | CEO respondió las decisiones el 10-dic por documento (el formulario web quedó vacío). Volcado en `backlog.md` v1.2 (§P4 estado por decisión, §P5 ampliaciones no aprobadas) y `arquitectura.md`. Lo pendiente lo pregunta el CEO a la contadora con su «Guía de consultas» (38 preguntas). Linear **todavía no** refleja v1.2 |
| Rama | `docs/respuestas-ceo-dec` |
| Siguiente paso concreto | (1) CTO aprueba los cambios y el PR; (2) subagente Sonnet sincroniza Linear con `backlog.md` v1.2 (issues DEC con estado y respuesta, historias editadas, CAN-01, CTB-07, EF-10; P5 no entra); (3) M0: DEV-01 y DEV-02 sin esperar a la contadora (lo pendiente es parámetro). Bloqueos reales: DEC-15 costos antes de DEV-03 (~20-dic); cuentas v0 de la ventanilla validadas antes del 20-dic; fecha de devolución de ahorros 2026 (pregunta 07) |

## Estado actual

- No hay código de producto todavía. Stack decidido: Next.js + Supabase + Vercel ([`arquitectura.md`](arquitectura.md)).
- Fuentes del cliente en `Documentos sobre los cuales determinar el plan de implementacion del proyct/` — **ignoradas por git** (327 MB, ejecutables del legado, chat con credenciales y datos personales). No moverlas al repo.

## Documentos

| Documento | Contenido |
|---|---|
| [`evaluacion-contable.md`](evaluacion-contable.md) | Diagnóstico contable-financiero, hallazgos, recomendación de go-live |
| [`evaluacion-backlog.md`](evaluacion-backlog.md) | Pasante vs CEO v2.0 vs corrección senior; destino de cada historia |
| [`arquitectura.md`](arquitectura.md) | Stack, modelo de datos, motor contable, seguridad, migración, costos |
| [`backlog.md`](backlog.md) | Backlog final (fuente única para Linear), milestones, decisiones pendientes (§P4) |
| [`plan-implementacion.md`](plan-implementacion.md) | Plan aprobado por el CTO el 9-dic-2026 |
| [`plan-cuentas.md`](plan-cuentas.md) | Plan para la propuesta del plan de cuentas v1 (DEC-01): diagnóstico del plan actual, criterios, pasos y meta 20-dic |
| [`linear.md`](linear.md) | Proyectos, documentos y mapa ID → issue de Linear |
| [`fuentes/respuestas-ceo-2026-12-10.md`](fuentes/respuestas-ceo-2026-12-10.md) | Respuestas definitivas del CEO (v2.0, 10-dic). Los PDF (respuestas, guía de consultas a la contadora, DEC-23 módulo EEFF) están en la carpeta de fuentes ignorada, subcarpeta `ceo-2026-12-10/` |
| [`artifacts/decisiones-contadora.html`](artifacts/decisiones-contadora.html) | Formulario de 18 decisiones (todas las de §P4 salvo DEC-15, costos, que es del CEO). Publicado en https://claude.ai/artifact/2b4Khv6L7fLDdEgJzUe4KR (privado; el CTO lo comparte como Contributor). Respuestas en la db del artifact, colección `respuestas`, un documento por ID |

## Decisiones registradas

| Fecha | Decisión | Quién |
|---|---|---|
| 9-dic-2026 | Stack Next.js + Supabase | CTO |
| 9-dic-2026 | MVP al 28-dic = operativo + contable núcleo; resto enero–febrero | CTO |
| 9-dic-2026 | Revisión del CEO v2.0 como base del backlog; backlog de la pasante sustituido | Dirección técnica |
| 9-dic-2026 | Go-live en dos cortes: operativo 28-dic, contable 1-ene-2027 (saldos provisionales + ajuste); corrida en paralelo con asiento resumen diario; regla de corte 20-dic | Propuesta tras crítica adversarial, pendiente de validar con CEO |
| 9-dic-2026 | Se mantiene CXP-02 en el MVP pese a la crítica (sin pagos, la CxP no sirve desde el 1-ene) | Dirección técnica |
| 9-dic-2026 | Merge del PR #1 sin CI, con OK explícito del CTO | CTO |
| 9-dic-2026 | Las decisiones de negocio viven en `backlog.md` §P4 (no en un archivo aparte, para no duplicar) | Dirección técnica |
| 10-dic-2026 | Respuestas P4: kardex por vehículo; 48 hojas solo condicionan el Canastón (sin bloqueo de gestión); fondos como dimensión analítica; solo efectivo; 3 roles; un plan oficial; QUIVO propone el plan nuevo; retenciones manuales; promedio ponderado móvil (propuesta) | CEO |
| 10-dic-2026 | Ventanilla contabiliza sobre plan v0 (actual de Contabilidad Visual); apertura 2027 con saldos conciliados; v1 al 1-ene si se aprueba antes del 20-dic, si no traspaso v0→v1 (CTB-07) | Propuesta dirección técnica, **pendiente OK del CTO** |
| 10-dic-2026 | La propuesta del plan de cuentas v1 pasa de Anett al CTO | CTO |
| 10-dic-2026 | Migración de 3–5 años y módulo DEC-23 quedan en §P5 fuera del calendario hasta aprobar alcance y costo | Propuesta dirección técnica, **pendiente CEO/CTO** |

## No verificado

- Normativa tributaria y laboral boliviana 2026.
- Acceso al servicio web del BCB.
- Costos de Supabase Pro / Vercel Pro (no contratados; requieren aprobación, DEC-15).

## Registro de planes cerrados

(vacío)
