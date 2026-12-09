# Arquitectura de software — Sistema Contable SMTT

| | |
|---|---|
| Fecha | 9-dic-2026 |
| Estado | Stack aprobado por el CTO; v1.1 con la crítica adversarial (Opus, 9-dic) aplicada |
| Stack | Next.js (App Router, TypeScript) · Supabase (Postgres, Auth, Storage) · Vercel |

## 1. Principios

1. **Una operación, un registro, varios efectos** (cap. 6). El usuario registra la operación; caja, kardex, inventario, auxiliares, comprobante y asiento se derivan en la **misma transacción**. O todo o nada.
2. **La contabilidad vive en la base de datos, no en la pantalla.** Las reglas contables, permisos y validaciones se ejecutan en Postgres (funciones y restricciones). El frontend solo captura y muestra. Así se cumple "aplicar permisos también en el servidor" (VAL-10) y ningún cliente puede saltarse una regla.
3. **Nada se borra.** Asientos, comprobantes y bitácora son inmutables; correcciones por anulación o reversión vinculadas al original.
4. **Los auxiliares concilian por construcción.** El saldo de ahorro de un afiliado, su deuda o la de un proveedor salen de las mismas líneas de asiento que el mayor (línea con `persona_id` y, si aplica, `obligacion_id`). El saldo de una obligación es la suma de sus líneas; `aplicacion_pago` solo vincula. No hay un segundo libro que pueda desincronizarse.
5. **Una operación = una caja + una moneda + una serie.** El cobro de hoja + ahorro en ventanilla son dos operaciones (HR en caja de ingresos, AH en caja de ahorro) creadas en una sola transacción. Así cada arqueo cuadra con su caja física.
6. **Reglas con vigencia.** Tarifas, reglas contables y parámetros salariales tienen `vigente_desde/hasta`. Un cambio nunca reescribe la historia.
7. **Lo más simple que cumpla.** Sin microservicios, sin colas, sin event sourcing. Un monolito Next.js + Postgres alcanza holgadamente para ~150 operaciones/día.

## 2. Vista general

```
Navegador (ventanilla / contadora / admin)
   │  HTTPS
Next.js en Vercel ── Server Components (lectura) ── Server Actions (escritura)
   │                                   │
   │                         supabase.rpc('registrar_operacion', …)
   ▼                                   ▼
Supabase Auth (JWT)        Postgres (sa-east-1)
                            ├─ esquema app: tablas + RLS por org y rol
                            ├─ funciones SECURITY DEFINER (motor contable)
                            ├─ triggers: Debe=Haber, inmutabilidad, bitácora
                            └─ vistas: libros, reportes, auxiliares
                           Storage: respaldos de documentos (extractos, facturas)
```

- **Lectura**: vistas SQL (`v_libro_diario`, `v_mayor`, `v_sumas_saldos`, `v_reporte_caja_diaria`, `v_kardex`, `v_saldo_ahorro`) creadas **`with (security_invoker = true)`**: sin eso Postgres las ejecuta con privilegios del dueño y se saltan la RLS. Prueba pgTAP entre organizaciones por cada vista.
- **Escritura**: solo por funciones RPC. Las tablas contables no tienen permisos `INSERT/UPDATE/DELETE` para los roles de la app.
- **Impresión**: recibos y comprobantes como páginas con CSS `@page` (media carta o térmica 80 mm, a confirmar con la contadora). Reportes: tabla imprimible + exportación Excel (exceljs). PDF server-side solo si el navegador no alcanza.
- **Zona horaria**: las funciones calculan explícitamente `(now() at time zone 'America/La_Paz')::date`; no se depende de la zona configurada en la base. "Mismo día" = fecha real de creación, no la fecha contable.
- **Medios de pago**: efectivo, QR y transferencia. QR/transferencia van a la cuenta bancaria y se excluyen del arqueo de efectivo.

## 3. Modelo de datos (lógico)

Toda tabla de negocio lleva `org_id` (sindicato). Claves primarias `uuid`; **claves foráneas compuestas `(org_id, id)`** para que la base rechace referencias entre organizaciones; códigos visibles (`SOC-0001`, `VEH-001`, `CXC-001`) únicos por organización.

### 3.1 Identidad y catálogos

| Tabla | Contenido clave |
|---|---|
| `org` | Sindicato, NIT, moneda base, zona horaria |
| `usuario_rol` | usuario (Supabase Auth) × org × rol (`ADM`, `CON`, `AUX`); activo |
| `persona` | Una sola identidad: nombre, CI/NIT, tipo (natural/jurídica), banderas `es_proveedor`, `es_trabajador`, `es_cliente` |
| `afiliacion` | persona × línea × `vigente_desde/hasta` × estado (alta, baja, reingreso); código de afiliación. Si DEC-05 define el mínimo de 48 por puesto, el kardex se asocia aquí y el vehículo es un atributo por vigencia |
| `vehiculo` | placa actual, línea, modalidad (camioneta, radio móvil, volqueta), estado |
| `vehiculo_placa_hist` | historial de placas |
| `titularidad` | persona × vehículo × `vigente_desde/hasta` |
| `centro_costo` | Administración, Pro-Canastón, Pro-Deporte, Pro-Festividad, FAS… |
| `concepto` | código (10000, 40000…), nombre, tipo (`servicio`, `material`, `ahorro`, `aporte`, `fondo_tercero`, `egreso`), unidad, centro de costo, roles habilitados, serie de comprobante, requiere vehículo/semana |
| `tarifa` | concepto × precio × moneda × vigencia |
| `producto` | concepto tipo material: stock mínimo, método de costo |

### 3.2 Plan de cuentas y motor

| Tabla | Contenido clave |
|---|---|
| `plan_cuentas` | versiones: `pruebas`, `oficial`, `externos`; una activa por org |
| `cuenta` | código jerárquico (`1.1.1.01`), nombre, padre, nivel, naturaleza (deudora/acreedora), clase (activo…gasto), `imputable`, `requiere_auxiliar`, moneda, activa |
| `regla_contable` | evento/concepto × condiciones (moneda, medio de pago, caja) × versión × vigencia |
| `regla_linea` | cuenta, lado (D/H), fórmula del importe (`total`, `costo`, `parte_ahorro`…), centro de costo, auxiliar (`persona`) |

### 3.3 Operaciones, comprobantes y asientos

| Tabla | Contenido clave |
|---|---|
| `operacion` | tipo, fecha contable (= jornada abierta para cajas), persona, vehículo, **una** caja/banco, **una** moneda, **una** serie, medio de pago, TC aplicado, total, estado (`registrada`, `anulada`, `corregida`, `contingencia`), `idempotency_key` único, `grupo_id` (operaciones creadas juntas en ventanilla), `operacion_origen_id`, `created_by/at` |
| `operacion_linea` | concepto, cantidad, precio, importe, semana/gestión (hojas), producto |
| `serie` + `contador` | HR, AH, MV, EG, IN, TR, CB…; último número por org (bloqueo de fila) |
| `comprobante` | serie, número, operación, reimpresiones, estado |
| `asiento` | número, fecha, periodo, tipo (ingreso/egreso/traspaso/ajuste/apertura/cierre), operación, estado (`contabilizado`, `anulado`), `revierte_a` |
| `asiento_linea` | cuenta, debe, haber (Bs), moneda, importe ME, TC, fondo/centro de costo, `persona_id`, `obligacion_id`, `vehiculo_id`, glosa. Restricción: cuenta en USD exige importe ME y TC con signo coherente |

### 3.4 Módulos

| Tabla | Contenido clave |
|---|---|
| `kardex_hoja` | unidad de cumplimiento (vehículo o afiliación, según DEC-05), persona titular a la fecha, gestión, semana (nula en regularizaciones), tipo (`compra`, `regularizacion`), operación, estado. Una fila por semana aunque un recibo compre varias. Índice único parcial `(org, unidad, gestion, semana) where tipo='compra' and estado<>'anulada'` (VAL-07). Semana 53 según DEC-05 |
| `obligacion` | CxC o CxP: código, persona, vehículo, concepto, origen, gestión, fecha, vencimiento, moneda, importe original, estado |
| `aplicacion_pago` | obligación × operación de pago × importe aplicado × TC |
| `movimiento_inventario` | producto, entrada/salida/ajuste, cantidad, costo unitario, operación |
| `caja` | `ingresos` / `ahorro` × moneda, cuenta contable, responsable |
| `cuenta_bancaria` | banco, número, moneda, cuenta contable |
| `arqueo` + `arqueo_conteo` | caja, moneda, apertura, corte, esperado (calculado), contado, diferencia, responsable, supervisor, estado, versión |
| `conciliacion_bancaria` + `extracto_mov` | cuenta, periodo, saldo extracto, partidas |
| `activo_fijo` + `depreciacion` | (fase 3) |
| `trabajador`, `parametro_normativo`, `planilla`… | (fase 3) |
| `periodo` / `gestion` | estado `abierto`, `en_revision`, `cerrado` |
| `tipo_cambio` | fecha, tipo (USD compra/venta/oficial, UFV), valor, fuente (`BCB`, `manual`), evidencia, usuario |
| `audit_log` | append-only: entidad, id, operación, actor, rol, acción, antes/después (jsonb), motivo, autorización, timestamp |

## 4. Motor contable (funciones)

| Función | Qué hace | Quién |
|---|---|---|
| `registrar_operacion(payload, idempotency_key)` | Valida rol, periodo abierto, tarifa vigente, stock, saldo de caja/ahorro, duplicidad de semana; inserta operación + líneas; toma número de serie; genera asiento desde `regla_contable`; actualiza kardex, inventario, obligaciones. Si la clave ya existe devuelve la operación original (T04) | AUX (conceptos habilitados), CON, ADM |
| `corregir_operacion(id, payload, motivo)` | Solo mismo día y jornada de caja no cerrada: anula la versión anterior (ver abajo) y registra la nueva con **número de comprobante nuevo**; el original queda "ANULADO" y vinculado; conserva creador original | CON, ADM |
| `anular_operacion(id, motivo)` | Mismo día: emite **contra-asiento con la misma fecha** y revierte kardex/stock/obligación; comprobante "ANULADO". Así ninguna vista necesita filtrar por estado para no duplicar efectos | CON, ADM |
| `revertir_operacion(id, motivo, payload_correcto?)` | Días anteriores: asiento inverso + registro correcto; impide doble reversión; periodo cerrado exige reapertura | ADM |
| `abrir_arqueo / cerrar_arqueo / reabrir_arqueo` | Esperado = apertura + entradas − salidas (no editable); conteo por denominación; diferencia visible sin ajuste automático | CON (reabrir: ADM) |
| `cerrar_periodo / reabrir_periodo` | Bloquea registros del periodo | CON / ADM |
| `cerrar_gestion` | Calcula faltantes de kardex (idempotente), asiento de cierre, apertura siguiente | CON con autorización ADM |

**Garantías en la base**

- Trigger de restricción diferido: por asiento, `sum(debe) = sum(haber)` y > 0 (VAL-05).
- Solo cuentas `imputable` y activas reciben líneas; `requiere_auxiliar` exige `persona_id`.
- Trigger de inmutabilidad que compara `OLD` y `NEW`: `DELETE` siempre rechazado; `UPDATE` solo si cambian únicamente `estado` (en un solo sentido, p. ej. `contabilizado → anulado`) y `anulado_por/at`. Sin banderas de sesión para saltarlo.
- Correlativo: `UPDATE contador SET ultimo = ultimo + 1 … RETURNING` dentro de la transacción → sin saltos ni duplicados bajo concurrencia.
- Concurrencia: `SELECT … FOR UPDATE` sobre el producto (stock, T05), la caja (VAL-01) y el saldo de ahorro del afiliado (VAL-02).
- Moneda extranjera: conversión a nivel de operación; el residuo de redondeo va a la línea mayor. Auxiliares agrupados por cuenta + persona + moneda; el arqueo en USD usa `importe_me`. La reexpresión (FX-02) genera una línea por auxiliar.
- Impuestos: el motor admite líneas de retención/impuesto activables por regla (TAX-00); en un egreso con retención sale el neto.
- Dinero `numeric(18,2)`; TC `numeric(18,6)`; nunca `float`.

## 5. Seguridad

- Supabase Auth con cuentas personales (sin usuarios compartidos). Roles en `usuario_rol`, leídos por las funciones con `auth.uid()`.
- **Funciones `SECURITY DEFINER`**: se saltan la RLS, así que cada una (1) deriva la org de `usuario_rol` vía `auth.uid()` y nunca la acepta del payload; (2) verifica que todo ID recibido pertenezca a esa org (además de las FK compuestas); (3) fija `SET search_path = ''` y usa nombres calificados; (4) `REVOKE EXECUTE … FROM public, anon` y `GRANT` solo a `authenticated`. Advisor de seguridad de Supabase en CI.
- RLS en todas las tablas: `org_id` del usuario + rol. AUX solo lee lo mínimo para vender (búsqueda de socio, vehículo, concepto, tarifa) y sus propios recibos.
- `service_role` nunca llega al navegador; solo migraciones y tareas de respaldo.
- Datos personales (CI, nombres): acceso por rol; exportaciones registradas en bitácora.
- Respaldos: backups diarios de Supabase (plan Pro) + exportación semanal descargable + **prueba de restauración documentada** antes del go-live (SEG-03).
- Bitácora: append-only frente a la app; el dueño de la base y `service_role` técnicamente podrían alterarla. Mitigación (SEG-02): cadena de hash por fila y exportación externa periódica. Queda documentado.
- Contingencia: si cae internet o el servicio, la ventanilla usa un talonario preimpreso de serie propia; la contadora registra esos recibos después con su fecha original (CNT-01).
- Credenciales del sistema actual: no se versionan; se rotan tras la migración.

## 6. Migración desde Contabilidad Visual

Fuente: SQL Server 2005 (`kallpalla2025`) y Excel de la contadora. Estrategia en **dos cortes**:

- **28-dic, corte operativo** (no depende del plan oficial): personas, vehículos, ahorro por afiliado, kardex 2026, stock, correlativos y saldo inicial de las 4 cajas. Ahorro y stock se cargan contra una cuenta transitoria "apertura pendiente".
- **1-ene-2027, corte contable**: saldos al 31-dic provisionales; asiento de ajuste de apertura cuando la contadora cierre 2026 en el sistema actual. Las operaciones del 28 al 31-dic se trasladan al sistema actual como asiento resumen diario (REP-05), que también alimenta la corrida en paralelo (comparación de saldos por cuenta, no de operaciones).
- **Plan de cuentas del go-live** = exportación del plan vigente de Contabilidad Visual (DEC-01). Si no llega a tiempo, el corte contable se mueve; nunca se registran asientos inmutables sobre el plan de pruebas en producción.

Orden de carga:

1. Personas y vehículos (con placa, línea, titular).
2. Saldos de ahorro por afiliado al corte (deben sumar la cuenta de control).
3. Kardex 2026 por vehículo (hojas compradas por semana) para la regularización de cierre.
4. Obligaciones abiertas CxC/CxP; préstamos en $us con capital e intereses separados (DEC-17).
5. Último número de cada serie.
5b. Stock inicial por producto (cantidad, costo; costo constante hasta DEC-07).
6. Saldos de apertura del balance aprobados por la contadora (CTB-03).

Herramienta: plantillas Excel con validación por fila (más simple y auditable que una conexión directa a SQL Server 2005). Cada carga produce un reporte de control: conteos y totales vs. origen.

## 7. Calidad y entrega

- Migraciones SQL versionadas en `supabase/migrations`; entorno local con `supabase start`.
- **Pruebas de base de datos (pgTAP)**: simulación del cap. 9 completa como prueba de aceptación; T01–T14; permisos negativos por rol.
- Pruebas de UI críticas con Playwright (ventanilla, arqueo).
- CI en GitHub Actions: typecheck, lint, pgTAP, build. Branch protection con esos checks antes de habilitar merge automático.
- Entornos: `local` → `staging` (Supabase branch/proyecto) → `prod`.

## 8. Costos de infraestructura (requieren aprobación del CTO)

| Servicio | Plan | Costo aprox. | Motivo |
|---|---|---|---|
| Supabase | Pro | ~US$25/mes | Backups diarios, sin pausa por inactividad |
| Vercel | Pro | ~US$20/mes por miembro | Hobby no admite uso comercial |

No contratado. Precios a confirmar al momento de contratar.

## 9. Decisiones registradas

| Decisión | Alternativa descartada | Motivo |
|---|---|---|
| Lógica contable en funciones Postgres | Lógica en server actions TS | Atomicidad, un solo punto de verdad, permisos imposibles de saltar |
| Auxiliares derivados de `asiento_linea.persona_id` | Tablas de saldo por módulo | Conciliación por construcción; sin doble mantenimiento |
| `persona` única con banderas | Tablas separadas socio/tercero | Evita duplicar a quien es socio y proveedor a la vez |
| `org_id` + RLS desde el inicio | Instancia única | Posibles otros sindicatos; costo marginal hoy |
| Migración por plantillas Excel | ETL directo a SQL Server 2005 | Auditable por la contadora; el servidor legado es frágil |
| TC manual con evidencia en el MVP | BCB automático desde el día 1 | Servicio BCB no probado (EXT-01) |
| Una operación por caja/moneda/serie | Operación multicaja | Cada arqueo cuadra con su caja física; series HR y AH separadas |
| Anulación por contra-asiento | Filtrar por estado en cada vista | Un filtro olvidado duplicaría efectos |
| Dos cortes (operativo 28-dic, contable 1-ene) | Corte único el 28-dic | No se puede aprobar un balance de apertura antes de cerrar la gestión |
