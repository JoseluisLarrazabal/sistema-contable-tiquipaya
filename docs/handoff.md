# Handoff — Sistema Contable SMTT

Documento vivo. Se actualiza al cerrar cada iteración o PR.

## Reanudación (leer primero)

| | |
|---|---|
| Hito activo | Arrancar M0 Fundaciones (atrasado: era 9–12 dic) |
| Plan | [`plan-implementacion.md`](plan-implementacion.md) |
| Estado | DEV-01, DEV-02 y ROL-01 mergeados (PR #4, #5, #6). PER-01 + NUM-01 en PR: gestiones contiguas de 12 meses calendario, periodos abierto/en revisión/cerrado con `FOR SHARE`, `app.hoy()`, series sin saltos (prueba de 50 sesiones en CI). Revisado por Opus (hallazgos aplicados). AUD-01 en corrección tras review Opus |
| Rama | `feat/per-num-periodos-correlativos`; luego `feat/aud-01-bitacora` |
| Siguiente paso concreto | (1) Mergear PER/NUM, luego AUD-01 (rebase sobre `main`; migraciones con versión posterior a la última de `main`; AUD-01 debe enganchar el trigger a `gestion`, `periodo`, `parametro_gestion`, `serie`). (2) CTB-01, CC-01, CTB-02, QA-01; CAT-01 con el tope de conceptos AUX (ver `arquitectura.md` §5, Roles). (3) Asignar a Anett los issues de `linear.md` cuando el CTO la invite al workspace. (4) Plan de cuentas: esperar exportaciones de la contadora. Bloqueos: DEC-15 costos antes de DEV-03 (~20-dic); fecha de devolución de ahorros 2026 |

## Estado actual

- Desarrollo local: ver [`README.md`](../README.md). Supabase local usa puertos desplazados +200 (API 54521, DB 54522, Studio 54523) para no chocar con otros proyectos de la máquina.
- `next.config.ts` trae `cacheComponents` y `partialPrefetching` del scaffold de Next 16.5; se mantienen mientras no molesten.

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
| 10-dic-2026 | El repo será **público** y sin GitHub Pro. Se le advirtió que `docs/` y el historial contienen finanzas del cliente, situación tributaria, condiciones comerciales y nombres. Lo gestiona el CTO | CTO |
| 10-dic-2026 | Regla global 4: merge sin confirmación si CI verde y gates de revisión pasados, aunque no haya branch protection | CTO |
| 10-dic-2026 | Merge del PR #3 con OK explícito del CTO; instrucción de continuar el proyecto | CTO |
| 10-dic-2026 | ROL-01 sin tabla de permisos por acción: control grueso con `exigir_rol` en cada RPC y tope de conceptos AUX en CAT-01 (una sola fuente de verdad) | Dirección técnica, tras review Opus |
| 10-dic-2026 | Periodos contables = meses calendario (DEC-05); gestiones contiguas; serie usada no cambia su correlativo | Dirección técnica, tras review Opus |
| 10-dic-2026 | Migración de 3–5 años y módulo DEC-23 quedan en §P5 fuera del calendario hasta aprobar alcance y costo | Propuesta dirección técnica, **pendiente CEO/CTO** |

## No verificado

- Normativa tributaria y laboral boliviana 2026.
- Acceso al servicio web del BCB.
- Costos de Supabase Pro / Vercel Pro (no contratados; requieren aprobación, DEC-15).

## Registro de planes cerrados

(vacío)
