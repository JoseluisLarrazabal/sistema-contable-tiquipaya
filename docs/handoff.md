# Handoff — Sistema Contable SMTT

Documento vivo. Se actualiza al cerrar cada iteración o PR.

## Reanudación (leer primero)

| | |
|---|---|
| Hito activo | Entrega completa de P1 el 28-dic |
| Plan | [`plan-28-dic.md`](plan-28-dic.md) (activo) · [`plan-produccion.md`](plan-produccion.md) (cuentas creadas, falta la conexión para migrar) · [`plan-fondos-nivelacion-frecuencias.md`](plan-fondos-nivelacion-frecuencias.md) (bloque 19–20 dic) · [`plan-implementacion.md`](plan-implementacion.md) (general) |
| Estado | M0 base mergeada: DEV-01, DEV-02, ROL-01, PER-01 + NUM-01, AUD-01 (PR #4–#8), CTB-01 + CC-01 (PR #11), ID-01 + ID-02 (PR #13), CTB-02a (PR #14), CTB-02b (PR #15), UI-01 (PR #16), CAT-01 (PR #17), AUX-01 base de datos (PR #18). AUX-01 pantalla de cobro (PR #19). AUX-06 impresión (PR #20). Pantalla de socios y vehículos (PR #23). Caja diaria con saldo por caja (PR #24). Calendario operativo (PR #27). Configuración inicial, parte A (PR #28). En curso: egresos OPE-02 ([`plan-egresos.md`](plan-egresos.md)), nivelación y frecuencias ([`plan-fondos-nivelacion-frecuencias.md`](plan-fondos-nivelacion-frecuencias.md)). Avance: 54 de 166 puntos del MVP (33 %) |
| Rama | Una por bloque; ver el siguiente paso |
| Siguiente paso concreto | Seguir [`plan-28-dic.md`](plan-28-dic.md). En main: calendario operativo (PR #27), configuración parte A (PR #28), reparto por fondo (PR #29), egresos (PR #30) y la base de datos de nivelación y frecuencias (PR #32); faltan sus pantallas (parte C de [`plan-fondos-nivelacion-frecuencias.md`](plan-fondos-nivelacion-frecuencias.md)). Usuarios, plan de cuentas y arranque de la base vacía (CFG-01c, PR #31). Conceptos, precios y cuenta contable desde la pantalla (CFG-01b, PR #35, [`plan-conceptos-tarifas.md`](plan-conceptos-tarifas.md)). Anulación de recibos y arqueo de caja (ROL-02, ARQ-01 a 05, [`plan-anulacion-arqueo.md`](plan-anulacion-arqueo.md)): PR de `feat/arq-anulacion-arqueo`. Otros ingresos (OPE-01, AUX-03, [`plan-ingresos.md`](plan-ingresos.md)): rama `feat/ope-01-ingresos`, rebasada sobre la anulación de main, con «Anular» en `/ingresos` para ADM/CON; falta el PR. En curso, con su plan en la rama: `feat/rep-reportes-diarios`. El primer despliegue de Vercel funciona (20-dic) sobre una base todavía vacía. **Producción:** un solo proyecto de Supabase y uno de Vercel; el staging es el stack local ([`arquitectura.md`](arquitectura.md) §8). Activar «Require current password» en Supabase Auth y cargar `SUPABASE_SERVICE_ROLE_KEY` solo en el servidor |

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
| [`plan-cuentas.md`](plan-cuentas.md) | Diagnóstico del plan actual y criterios (DEC-01) |
| [`plan-cuentas-modelo/`](plan-cuentas-modelo/README.md) | Plan de cuentas V1.1: propuesta V1.0 del CEO con correcciones, CSV importable, mapa de conceptos y preguntas |
| [`plan-motor-contable.md`](plan-motor-contable.md) | Diseño del libro y del motor de reglas (CTB-02) |
| [`linear.md`](linear.md) | Proyectos, documentos y mapa ID → issue de Linear |
| [`fuentes/respuestas-ceo-2026-12-10.md`](fuentes/respuestas-ceo-2026-12-10.md) | Respuestas definitivas del CEO (v2.0, 10-dic). Los PDF (respuestas, guía de consultas a la contadora, DEC-23 módulo EEFF) están en la carpeta de fuentes ignorada, subcarpeta `ceo-2026-12-10/` |
| [`fuentes/archivos-ceo-2026-12-20.md`](fuentes/archivos-ceo-2026-12-20.md) | Excel, presentación y fotos que envió el CEO el 20-dic: cruce con el backlog, lo que se agregó (CC-02, CXC-01, CXC-02, KAR-01), la decisión nueva DEC-28 y los valores por defecto. Los originales no se versionan |
| [`artifacts/decisiones-contadora.html`](artifacts/decisiones-contadora.html) | Formulario de 18 decisiones (todas las de §P4 salvo DEC-15, costos, que es del CEO). Publicado en https://claude.ai/artifact/2b4Khv6L7fLDdEgJzUe4KR (privado; el CTO lo comparte como Contributor). Respuestas en la db del artifact, colección `respuestas`, un documento por ID |
| [`respaldo.md`](respaldo.md) | Respaldo externo cifrado (SEG-03): qué se guarda, retención, restauración tras un desastre y simulacro mensual |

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
| 18-dic-2026 | Caja diaria: saldo por caja desde la vista `security_invoker` `app.caja_movimiento` (no funciones por fila con `SET search_path`: 894 ms → 14,5 ms con 30 mil operaciones); anulaciones de días anteriores en columna aparte; usuario mostrado por correo | Dirección técnica, tras review Opus |
| 18-dic-2026 | La devolución de ahorros 2026 (28–31-dic) se hace desde el sistema actual: el nuevo arranca en 0 km sin saldos de ahorro; AHO-03 queda en enero. Si la contadora espera hacerlo desde el sistema nuevo, decide el CTO | Dirección técnica (respuesta a DEC-14 de Anett) |
| 18-dic-2026 | El CEO entregó su plan de cuentas V1.0 (262 cuentas). Se adopta como base y reemplaza el borrador propio. V1.1 = V1.0 con 6 códigos cambiados (chocaban con códigos viejos de otro significado), 2 cuentas nuevas en $us y la caja de ahorro activa. Importa y activa en una base local. Falta la contadora (DEC-24 a DEC-26, asignados a Anett). Pendiente en el motor, antes del primer asiento de hojas en producción: reparto por fondo (CC-01) y concepto propio para la nivelación | CTO (pidió revisar y corregir) / dirección técnica (correcciones) |
| 18-dic-2026 | El 28-dic se entrega el alcance completo de P1, sin recorte. Dirección técnica advirtió que el plazo también depende de terceros (producción, respuestas de la contadora, prueba y capacitación) | CTO |
| 18-dic-2026 | Egresos sin retenciones: la contadora confirmó que no las hacen. Salen de la pantalla y de `registrar_egreso`; el motor conserva la capacidad | Dirección técnica |
| 18-dic-2026 | Anett consulta a la contadora en el grupo de WhatsApp y también por medio del CEO | CTO |
| 10-dic-2026 | Migración de 3–5 años y módulo DEC-23 quedan en §P5 fuera del calendario hasta aprobar alcance y costo | Propuesta dirección técnica, **pendiente CEO/CTO** |

## No verificado
- Anulación y arqueo (20-dic): la prueba en rojo en navegador se hizo solo para «anular con cobro pendiente»; los demás arreglos de la revisión se comprobaron con el arreglo puesto. Solo Chrome headless, rol CON y datos de demo. Si se anula mientras el panel «hecho» está abierto y la respuesta se pierde, el panel no cambia hasta reintentar. La pantalla de arqueo no se refresca sola: se entera de que otra persona cerró el conteo en la siguiente acción. Codex: no verificado (sin cuota).

- Codex (segunda opinión): sin cuota hasta el 3-ene-2027. Pendiente de correr sobre CTB-02a (PR #14), CTB-02b (PR #15), UI-01 (PR #16), CAT-01 y lo que se mergee hasta entonces.
- CTB-02a: tiempo de `crear_asiento` con miles de líneas tras quitar la concatenación cuadrática (antes, 4000 líneas = 4,1 s); (cómo informa PostgREST un error en el COMMIT quedó verificado en AUX-01: HTTP 400 con el código y mensaje originales, y la transacción se revierte entera).
- CTB-02b: tiempos medidos solo en local con 100 mil operaciones cargadas sin triggers (pendientes 0,22 s; lote de 200, 0,34 s). `guardar_caja` contra asientos en curso: sin prueba de concurrencia propia.
- CAT-01: la regla «tarifa pasada rechazada si hay ventas vivas» frente a una anulación en curso se reprodujo a mano en la re-revisión Opus (espera el bloqueo y decide bien en ambos casos); falta como caso j4 del script de concurrencia. Revisión: Opus (NO APTO, corregido; re-revisión APTO), seguridad, `/code-review`, ponytail. Codex: no verificado (sin cuota).
- AUX-01: revisión Opus NO APTO (anular no liberaba la semana si el uso del concepto había cambiado) → corregido, con prueba y mutación; seguridad cubierta por la revisión Opus. El chequeo final de total contra `p_total_esperado` solo está cubierto por mutación. Pruebas de `97_cobro_hoja` pasadas con la fecha simulada en 13 fechas (semana 53, semana 1, fin e inicio de año); el resto de archivos asume la fecha real. `/code-review`, ponytail y seguridad (sin hallazgos ≥8) aplicados. Registrado sin hacer: guarda del kardex con `pg_trigger_depth() > 1` (nit), refactor opcional sugerido por ponytail, gestión o semana fuera de rango en `operacion_linea` responde con el 23514 del CHECK (sin mensaje propio), la corrección del bloqueo de `fijar_uso_concepto` no tiene caso propio en el script de concurrencia. Codex: no verificado (sin cuota).
- AUX-01 pantalla de cobro: probada en Chrome sin cabeza (1366, 1024, 390; cobro con semanas y ahorro, respuesta perdida con Reintentar sin duplicar, Enter sostenido, cambio de vehículo bloqueado en vuelo). Sin probar en navegador: el motivo «entrada» (datos inválidos), el cobro de 54 semanas de punta a punta y el caso en que la recarga tras una respuesta perdida también falla (Descartar queda deshabilitado). Revisión: Opus (APTO con registrables), `/code-review`, ponytail, seguridad y gate de UI aplicados. Codex: no verificado (sin cuota).
- AUX-06 impresión: probada con PDF de la vista de impresión en Chrome sin cabeza (original sin sello, segunda impresión con COPIA, el DOM de impresión queda vacío tras `afterprint`). Sin probar: diálogo real de impresión, cancelarlo (la impresión ya quedó registrada: la siguiente sale COPIA, decisión aceptada), alineación contra el formulario físico y reimpresión desde «Últimos cobros» en el navegador. Pendientes registrados: la línea del vehículo es la actual (no hay historial de línea), el número HR sale sin ceros y el AH con seis dígitos, «TITULAR (SIN SEGURO)» no se imprime. Revisión: `/code-review` (6 hallazgos), ponytail y seguridad (sin hallazgos ≥8), todos aplicados. Codex: no verificado (sin cuota).
- Caja diaria: tests de BD 53 (oráculo independiente `pg_temp.ind`, traspaso USD→Bs anulado otro día, camino definer bajo AUX); pantalla probada en Chrome sin cabeza a 1366, 1024 y 390 (fecha de hoy, inválida y futura). Sin renderizar: saldo negativo y anulaciones previas ≠ 0 (solo tests de BD). Revisión: Opus (NO APTO → corregido → APTO), ponytail + gate de UI. Registrado sin hacer: la zona `America/La_Paz` fija en la página (la base usa `org.zona_horaria`); tarjetas y tabla en dos lecturas separadas (un cobro entre ambas las desalinea hasta recargar); una operación anulada en un día posterior no se marca al mirar el día original; `caja_diaria` suma toda la historia de la caja (28 ms con 30 mil filas; se acota con la apertura de ARQ-03). Codex: no verificado (sin cuota).
- Socios y vehículos (pantalla): probada en Chrome sin cabeza a 1366, 1024 y 760 (alta de persona y vehículo, cambio de placa, transferencia, cobro del vehículo nuevo, error de formulario, baja con aviso, corrección con «vigente desde», corte de red que conserva lo escrito). Sin probar: lector de pantalla real, redirección tras crear persona. Revisión: Opus (APTO; 2 «debe» corregidos), ponytail + gate de UI (3 Must corregidos). Registrado sin hacer: un vehículo de baja no aparece en la ficha de su último titular; `Suspense` sin fallback; la zona horaria fija `America/La_Paz` (`shortcut:` en `src/lib/fechas.ts`). Codex: no verificado (sin cuota).
- UI-01: probado en Chrome sin cabeza (escritorio 1366 y móvil 390); sin lector de pantalla real ni dispositivo táctil. Revisión: Opus (NO APTO, corregido), `/code-review`, ponytail, seguridad y gate de UI. Codex: no verificado (sin cuota).
- Normativa tributaria y laboral boliviana 2026.
- Acceso al servicio web del BCB.
- Si Vercel considera comercial este uso de Hobby (DEC-15).

## Registro de planes cerrados

(vacío)
