# Handoff — Sistema Contable SMTT

Documento vivo. Se actualiza al cerrar cada iteración o PR.

## Reanudación (leer primero)

| | |
|---|---|
| Hito activo | Recoger decisiones de negocio (P4) antes de M0 |
| Plan | [`plan-implementacion.md`](plan-implementacion.md) |
| Estado | Docs v1.1 listos (crítica Opus aplicada, 24/25). Linear poblado y verificado ([`linear.md`](linear.md)). PR #1 mergeado (OK del CTO, 9-dic). Formulario de decisiones publicado como artifact privado, esperando respuestas de CEO y contadora |
| Rama | `docs/formulario-decisiones` |
| Siguiente paso concreto | Cuando el CTO avise que se llenó: leer respuestas (`db_list` colección `respuestas` del artifact `0cda7972-cda0-439a-af6e-30dc346f6570`), registrarlas en `backlog.md` §P4 y cerrar los issues DEC en Linear. Luego: CEO valida decisiones D1 (vencen 13-dic: DEC-04, DEC-05, DEC-13, DEC-14, TAX-00, DEC-03) → arrancar M0 (DEV-01, DEV-02) |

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
| [`linear.md`](linear.md) | Proyectos, documentos y mapa ID → issue de Linear |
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

## No verificado

- Normativa tributaria y laboral boliviana 2026.
- Acceso al servicio web del BCB.
- Costos de Supabase Pro / Vercel Pro (no contratados; requieren aprobación, DEC-15).

## Registro de planes cerrados

(vacío)
