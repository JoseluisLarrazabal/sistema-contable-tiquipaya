# Handoff — Sistema Contable SMTT

Documento vivo. Se actualiza al cerrar cada iteración o PR.

## Reanudación (leer primero)

| | |
|---|---|
| Hito activo | M0 Fundaciones (era 9–12 dic) |
| Plan | [`plan-implementacion.md`](plan-implementacion.md) · activo: [`plan-motor-contable.md`](plan-motor-contable.md) (CTB-02) |
| Estado | M0 base mergeada: DEV-01, DEV-02, ROL-01, PER-01 + NUM-01, AUD-01 (PR #4–#8), CTB-01 + CC-01 (PR #11), ID-01 + ID-02 (PR #13), CTB-02a (PR #14), CTB-02b (PR #15), UI-01 (PR #16), CAT-01 (PR #17), AUX-01 base de datos (PR #18). AUX-01 pantalla de cobro (PR #19). AUX-06 impresión (PR #20). Pantalla de socios y vehículos (ID-01/ID-02 UI) va en el PR que trae esta línea. En curso: caja diaria con saldo por caja (`feat/caj-caja-diaria`, plan en [`plan-caja-diaria.md`](plan-caja-diaria.md)) y egresos OPE-02 (`feat/ope-02-egresos`, plan en [`plan-egresos.md`](plan-egresos.md)). Avance: 52 de 166 puntos del MVP (31 %; ID-01/02 ya contaban por su base de datos) |
| Rama | `feat/id-socios-pantalla` (pantalla de socios y vehículos, plan en [`plan-socios-vehiculos.md`](plan-socios-vehiculos.md)) |
| Siguiente paso concreto | (1) Calibrar la impresión contra el formulario en blanco cuando llegue (pedido a la contadora el 14-dic). (2) Caja diaria con saldo por caja (`feat/caj-caja-diaria`), después egresos (OPE-02) y arqueo (ARQ-03, ARQ-01/02, ARQ-05). (3) QA-01, DEMO-01, CFG-01. **Alcance en revisión**: recorte propuesto al CTO el 14-dic (demo 18-dic: login, socio y vehículo, cobro de hoja + ahorro, recibo impreso; 28-dic: ventanilla, egresos, apertura y arqueo, anulación del mismo día, 4 reportes diarios, respaldo, configuración inicial; el resto en enero), **sin respuesta aún**; se trabaja en ese orden. (4) Anett tiene 9 issues asignados (`linear.md`); DEC-03, DEC-06 y DEC-14 vencieron el 13-dic sin respuesta. **Sistema nuevo, sin migración, entrega 0 km** (`backlog.md`). **Corte directo el 28-dic, sin paralelo.** Bloqueo: fecha de devolución de ahorros 2026 (DEC-14) |

## Estado actual

- Desarrollo local: ver [`README.md`](../README.md). Supabase local usa puertos desplazados +200 (API 54521, DB 54522, Studio 54523) para no chocar con otros proyectos de la máquina.
- `next.config.ts` trae `cacheComponents` y `partialPrefetching` del scaffold de Next 16.5; se mantienen mientras no molesten.

- Código de producto: base de datos (`supabase/`) y la primera pantalla (login, menú por rol, búsqueda de vehículo). Datos de demostración locales: `pnpm db:demo` (usuarios en `README.md`; se niega a correr fuera de la base local). Stack: Next.js + Supabase + Vercel, planes gratis ([`arquitectura.md`](arquitectura.md)).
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
| [`plan-motor-contable.md`](plan-motor-contable.md) | Diseño del libro y del motor de reglas (CTB-02) |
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
| 10-dic-2026 | Los datos reales del cliente (plan de cuentas, saldos, socios, vehículos, kardex, stock, correlativos) no se cargan durante el desarrollo: el cliente los entrega al final. Se desarrolla y prueba con datos ficticios. Consecuencia: el plan v1 no llega al 20-dic y 2027 arranca en v0, salvo que los datos lleguen antes | CTO |
| 10-dic-2026 | Vercel gratis y Supabase gratis por el momento; se descartan los planes Pro. El CTO fue advertido de que Vercel Hobby no admite uso comercial (`arquitectura.md` §8) | CTO |
| 10-dic-2026 | La contadora no acepta arrancar el 28-dic en paralelo con el cierre, ni puede exportar catálogo o saldos de ahorro. Se mantiene el 28-dic como corte directo, sin paralelo; descartado el 1-feb-2027 propuesto por dirección técnica | CTO |
| 10-dic-2026 | Entrega 0 km: el sistema se entrega listo para usar y vacío; se prueba con datos ficticios; la migración es posterior | CTO |
| 10-dic-2026 | Sistema nuevo, sin migración: no se cargan cuentas ni saldos del sistema actual ni se espera el `.bak`; se descartan MIG-*, la historia 2022–2026 y el traspaso v0→v1. El plan de cuentas es diseño propio (plan modelo importable). Los formatos de impresión de la contadora (HR, ahorro, venta de materiales) se mantienen | CTO |
| 10-dic-2026 | Contabilidad Visual es solo referencia: se toma lo que el negocio necesita (conceptos, series, formatos, reportes), no su diseño ni sus defectos. El objetivo es un sistema mejor | CTO |
| 14-dic-2026 | Anett aceptó la invitación a Linear; se le asignan 9 issues (`linear.md`) | CTO |
| 14-dic-2026 | El libro exige aislamiento READ COMMITTED y `tc` ≤ 1000. El dueño de la base puede saltarse los triggers (`session_replication_role`, `DISABLE TRIGGER`): no se puede impedir desde la base, queda para SEG-02 | Dirección técnica, tras review Opus |
| 14-dic-2026 | CTB-02b: el asiento debe mover cada caja exactamente como la operación; la regla de moneda específica gana siempre (revisable con la contadora); una operación sin asiento solo se anula en su mismo mes. Detalle en `plan-motor-contable.md` | Dirección técnica, tras review Opus |
| 14-dic-2026 | Pantallas: el CTO eligió la propuesta visual A («libro de caja») sobre la B («talonario»), con tres correcciones: saldo separado por caja (no sumar ingresos y ahorro), Enter con el efectivo vacío no cobra, ahorro vacío por defecto (voluntario). Copia en `artifacts/ventanilla-a.html` | CTO |
| 15-dic-2026 | UI-01: sesión solo en cookies httpOnly del servidor (sin cliente de Supabase en el navegador); sin sesión, el proxy redirige a `/entrar`; token rechazado (4xx) = anónimo, caída (red, 5xx) = página de error con «Salir y entrar de nuevo»; plazo de 8 s por llamada a Auth. Pendientes antes de producción en `arquitectura.md` §5 | Dirección técnica, tras review Opus |
| 14-dic-2026 | Una hoja = una operación = un número HR (el reporte real del 3-nov muestra 124 hojas, cada una con su número, y la hoja impresa tiene un solo campo semana). Pagar 4 semanas = 4 recibos HR y a lo sumo un AH, unidos por `grupo_id`. Semanas ISO; gestión = año ISO (verificado con un recibo real: 3-nov-2026 = semana 45) | Dirección técnica |
| 15-dic-2026 | CAT-01: un concepto con tarifa solo admite entrada, sin caja destino, en BOB y con cantidad entera; editar un concepto conserva sus roles e importe libre. Qué conceptos se habilitan a AUX depende del criterio de la contadora al clasificarlos (p. ej. alquiler como ingreso libre) | Dirección técnica, tras review Opus |
| 15-dic-2026 | Linear y backlog orientados a datos ficticios: el equipo no carga, migra ni reproduce datos reales; pruebas, demos, UAT y capacitación usan DEMO-01; las DEC-* piden reglas y formatos; los datos reales los carga el sindicato con CFG-01. REP-05 cancelado (sin corrida en paralelo). Detalle en `backlog.md` v1.3 y `linear.md` | CTO |
| 15-dic-2026 | AUX-01: durante la semana ISO 53 se pueden cobrar 54 semanas (las 53 de la gestión más la 1 de la siguiente); recortar habría escondido una semana cobrable | Dirección técnica, tras review Opus |
| 18-dic-2026 | Socios y vehículos: pantallas solo sobre las RPC y vistas existentes (sin migración); el documento completo solo en el formulario de edición plegado; las correcciones admiten «vigente desde»; quitar la línea a un vehículo no se ofrece (la RPC conserva la línea si llega vacía) | Dirección técnica, tras review Opus |
| 18-dic-2026 | El CTO delega la toma de decisiones técnicas del plan (goal: «implementar como fullstack senior… completa potestad en la toma de decisiones siguiendo los estándares del plan»); solo se le consulta lo que exige su intervención (cuentas, accesos) | CTO |
| 10-dic-2026 | Migración de 3–5 años y módulo DEC-23 quedan en §P5 fuera del calendario hasta aprobar alcance y costo | Propuesta dirección técnica, **pendiente CEO/CTO** |

## No verificado

- Codex (segunda opinión): sin cuota hasta el 3-ene-2027. Pendiente de correr sobre CTB-02a (PR #14), CTB-02b (PR #15), UI-01 (PR #16), CAT-01 y lo que se mergee hasta entonces.
- CTB-02a: tiempo de `crear_asiento` con miles de líneas tras quitar la concatenación cuadrática (antes, 4000 líneas = 4,1 s); (cómo informa PostgREST un error en el COMMIT quedó verificado en AUX-01: HTTP 400 con el código y mensaje originales, y la transacción se revierte entera).
- CTB-02b: tiempos medidos solo en local con 100 mil operaciones cargadas sin triggers (pendientes 0,22 s; lote de 200, 0,34 s). `guardar_caja` contra asientos en curso: sin prueba de concurrencia propia.
- CAT-01: la regla «tarifa pasada rechazada si hay ventas vivas» frente a una anulación en curso se reprodujo a mano en la re-revisión Opus (espera el bloqueo y decide bien en ambos casos); falta como caso j4 del script de concurrencia. Revisión: Opus (NO APTO, corregido; re-revisión APTO), seguridad, `/code-review`, ponytail. Codex: no verificado (sin cuota).
- AUX-01: revisión Opus NO APTO (anular no liberaba la semana si el uso del concepto había cambiado) → corregido, con prueba y mutación; seguridad cubierta por la revisión Opus. El chequeo final de total contra `p_total_esperado` solo está cubierto por mutación. Pruebas de `97_cobro_hoja` pasadas con la fecha simulada en 13 fechas (semana 53, semana 1, fin e inicio de año); el resto de archivos asume la fecha real. `/code-review`, ponytail y seguridad (sin hallazgos ≥8) aplicados. Registrado sin hacer: guarda del kardex con `pg_trigger_depth() > 1` (nit), refactor opcional sugerido por ponytail, gestión o semana fuera de rango en `operacion_linea` responde con el 23514 del CHECK (sin mensaje propio), la corrección del bloqueo de `fijar_uso_concepto` no tiene caso propio en el script de concurrencia. Codex: no verificado (sin cuota).
- AUX-01 pantalla de cobro: probada en Chrome sin cabeza (1366, 1024, 390; cobro con semanas y ahorro, respuesta perdida con Reintentar sin duplicar, Enter sostenido, cambio de vehículo bloqueado en vuelo). Sin probar en navegador: el motivo «entrada» (datos inválidos), el cobro de 54 semanas de punta a punta y el caso en que la recarga tras una respuesta perdida también falla (Descartar queda deshabilitado). Revisión: Opus (APTO con registrables), `/code-review`, ponytail, seguridad y gate de UI aplicados. Codex: no verificado (sin cuota).
- AUX-06 impresión: probada con PDF de la vista de impresión en Chrome sin cabeza (original sin sello, segunda impresión con COPIA, el DOM de impresión queda vacío tras `afterprint`). Sin probar: diálogo real de impresión, cancelarlo (la impresión ya quedó registrada: la siguiente sale COPIA, decisión aceptada), alineación contra el formulario físico y reimpresión desde «Últimos cobros» en el navegador. Pendientes registrados: la línea del vehículo es la actual (no hay historial de línea), el número HR sale sin ceros y el AH con seis dígitos, «TITULAR (SIN SEGURO)» no se imprime. Revisión: `/code-review` (6 hallazgos), ponytail y seguridad (sin hallazgos ≥8), todos aplicados. Codex: no verificado (sin cuota).
- Socios y vehículos (pantalla): probada en Chrome sin cabeza a 1366, 1024 y 760 (alta de persona y vehículo, cambio de placa, transferencia, cobro del vehículo nuevo, error de formulario, baja con aviso, corrección con «vigente desde», corte de red que conserva lo escrito). Sin probar: lector de pantalla real, redirección tras crear persona. Revisión: Opus (APTO; 2 «debe» corregidos), ponytail + gate de UI (3 Must corregidos). Registrado sin hacer: un vehículo de baja no aparece en la ficha de su último titular; `Suspense` sin fallback; la zona horaria fija `America/La_Paz` (`shortcut:` en `src/lib/fechas.ts`). Codex: no verificado (sin cuota).
- UI-01: probado en Chrome sin cabeza (escritorio 1366 y móvil 390); sin lector de pantalla real ni dispositivo táctil. Revisión: Opus (NO APTO, corregido), `/code-review`, ponytail, seguridad y gate de UI. Codex: no verificado (sin cuota).
- Normativa tributaria y laboral boliviana 2026.
- Acceso al servicio web del BCB.
- Si Vercel considera comercial este uso de Hobby (DEC-15).

## Registro de planes cerrados

(vacío)
